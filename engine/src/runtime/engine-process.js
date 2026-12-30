import { auditionPlan, startCode, changeCode } from '../sc/circuit-audition.js';
import { renderLane } from './lane-render.js';
import { portableReview } from '../session/portable.js';
import { isDeepStrictEqual } from 'node:util';
import { MAX_CHANNELS } from '../contract/channel-limits.js';
import { inputChannels } from '../session/source-inputs.js';
import { createImpulseRenderer } from './impulse-render.js';
import { Measurements } from './measurements.js';
import { VstRack } from './vst-rack.js';
import { MutationTransaction } from './mutation-transaction.js';
import {
  laneSplitterCode,
  laneFileRestartCode,
  laneRecordStartCode,
  laneRecordStopCode,
} from '../sc/lane-splitters.js';
import { laneChanges, materialize, silentLanes, silentSources } from '../session/session-lanes.js';
import { spawn } from 'node:child_process';
import { EventEmitter } from 'node:events';
import dgram from 'node:dgram';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { ApiError } from '../contract/errors.js';
import {
  applySessionCode,
  laneVstOrderCode,
  outputLaneCode,
  sourceLaneCode,
  laneSendCode,
  processingModelsCode,
  setSourceVizCode,
  laneSpectrumCode,
  laneProbeEntries,
  sourceFileRestartCode,
} from '../sc/commands.js';
import { VIZ_MAX_INDEX } from '../contract/viz.js';
import { LANE_SPECTRUM_BANDS_HZ, LANE_SPECTRUM_RATE_HZ } from '../contract/analyzer.js';
import { VstCatalog } from './vst-catalog.js';
import { CommandQueue } from './command-queue.js';
import { buildVariant, variantSessionCode } from '../sc/variant-code.js';
import { MeterRelay } from './meter-relay.js';
import { Analyzer } from './analyzer.js';
import { OscListener } from './osc-listener.js';
import { resolveVstExtension } from './vst-extension.js';
import {
  Recorder,
  laneRecordingFileName,
  RECORDING_MAX_DATA_BYTES,
  RECORDING_MIN_FREE_BYTES,
  SAMPLE_FORMAT_BYTES,
} from './recorder.js';
import { ProcessRegistry, resolveScsynthWindows } from './process-registry.js';
import { EngineJournal, JOURNAL_CAPACITY } from './engine-journal.js';
import { ProcessSupervisor } from './process-supervisor.js';
import {
  DEFAULT_SIZING,
  SYNTHDEF_TIMEOUT_SECONDS,
  assertSessionFitsSizing,
  inputChannelsNeeded,
  computeServerOptions,
} from './server-options.js';
import { DEFAULT_TIMOXVASIO_ENGINE_EXE, DEFAULT_TIMOXVASIO_URL, TimoxVasioClient } from './timoxvasio-client.js';
import { spectrumPointProblem, rootLane, laneRenderInput } from '../contract/lanes.js';

const here = path.dirname(fileURLToPath(import.meta.url));
const SC_DIR = path.resolve(here, '..', '..', 'sc');

/** Pilote audio fixé par le contrat ; aucun champ de l'API ne le choisit. */
export const AUDIO_DEVICE = 'ASIO : TimoxVasio';
/** Ports UDP dédiés : jamais 57110 (autre produit) ni 57120 (port par défaut de sclang). */
export const SERVER_PORT = 57130;
export const DEFAULT_LANG_PORT = 57131;

export { JOURNAL_CAPACITY };
/** scsynth est déclaré muet après SCSYNTH_STALL_STATUSES statuts de suite sans réponse depuis plus de SCSYNTH_STALL_MS. */
export const SCSYNTH_STALL_MS = 5000;
export const SCSYNTH_STALL_STATUSES = 3;

const fwd = (p) => p.replaceAll('\\', '/');
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const busy = (message) => new ApiError('ENGINE_BUSY', 409, message);
async function verifyOscPorts(ports) {
  for (const port of ports) {
    await new Promise((resolve, reject) => {
      const probe = dgram.createSocket('udp4');
      probe.once('error', (error) => {
        probe.close();
        reject(busy(`Port UDP ${port} indisponible : ${error.message}`));
      });
      probe.bind(port, '0.0.0.0', () => probe.close(resolve));
    });
  }
}

/** Les routes TimoxVasio de SCMixer suivent les paires scsynth, les paires physiques et les applications des sources. */
const feeds = (session) =>
  session.sources.flatMap((s) =>
    s.inputs.filter((i) => i.feed).map(({ id, first, width, feed }) => [id, first, width, feed]),
  );
const routingChanged = (before, after) =>
  !isDeepStrictEqual(before.outputChannels, after.outputChannels) ||
  !isDeepStrictEqual(before.outputDestinations ?? {}, after.outputDestinations ?? {}) ||
  !isDeepStrictEqual(feeds(before), feeds(after));
const expectedInputChannels = (session) => [...new Set(session.sources.flatMap(inputChannels))].sort((a, b) => a - b);

export const DEFAULT_SC_DIR = 'C:\\Program Files\\SuperCollider-3.14.1';

/** Démarre sclang via supercolliderjs (chargé à la demande : absent des tests). */
export async function defaultLangFactory({ includePaths, langPort, scDir = DEFAULT_SC_DIR, onOutput = () => {} }) {
  const { default: sc } = await import('supercolliderjs');
  const sclang = process.env.SCLANG_PATH || (process.platform === 'win32' ? path.join(scDir, 'sclang.exe') : 'sclang');
  // Sans fenêtre de console : le service n'en a pas, Windows en ouvrirait une pour sclang (et scsynth qui
  // en hérite), et sa fermeture tuerait le moteur. La sortie est lue par le journal (GET /api/engine/log).
  class HiddenConsoleLang extends sc.lang.default {
    _spawnProcess(execPath, commandLineOptions) {
      return spawn(execPath, commandLineOptions, { cwd: path.dirname(execPath), windowsHide: true });
    }
  }
  // Instance créée avant boot() pour journaliser aussi la sortie du démarrage (compilation, erreurs).
  const lang = new HiddenConsoleLang({ sclang, conf: { includePaths }, stdin: false, echo: false, langPort });
  lang.on('stdout', (text) => onOutput('stdout', text));
  lang.on('stderr', (text) => onOutput('stderr', text));
  lang.on('error', (err) => onOutput('error', JSON.stringify(err)));
  await lang.boot();
  return lang;
}

/** Décodage d'une réponse /g_queryTree aplatie (copie réduite de hub/sc/query-tree.js). */
export function decodeServerTree(args) {
  const values = args.slice();
  if (values.length < 3) throw new Error('Réponse /g_queryTree incomplète');
  const [flag, rootId, rootCount] = values.map(Number);
  if (![0, 1].includes(flag) || !Number.isInteger(rootId) || !Number.isInteger(rootCount) || rootCount < 0) {
    throw new Error('En-tête /g_queryTree invalide');
  }
  let cursor = 3;
  let order = 0;
  const nodes = [];
  const parseChildren = (parentId, count) => {
    for (let child = 0; child < count; child += 1) {
      if (cursor + 1 >= values.length) throw new Error('Arbre /g_queryTree tronqué');
      const nodeId = Number(values[cursor++]);
      const childCount = Number(values[cursor++]);
      if (!Number.isInteger(nodeId) || !Number.isInteger(childCount) || childCount < -1)
        throw new Error('Nœud /g_queryTree invalide');
      const node = { nodeId, parentId, order: order++, kind: childCount < 0 ? 'synth' : 'group' };
      if (childCount < 0) {
        if (cursor >= values.length) throw new Error('Nom de Synth /g_queryTree manquant');
        node.synthDef = String(values[cursor++]);
        if (flag) {
          const controlCount = Number(values[cursor++]);
          if (!Number.isInteger(controlCount) || controlCount < 0 || cursor + controlCount * 2 > values.length) {
            throw new Error('Contrôles /g_queryTree invalides ou tronqués');
          }
          node.controls = {};
          for (let k = 0; k < controlCount; k += 1) {
            const name = String(values[cursor++]);
            node.controls[name] = values[cursor++];
          }
        }
      }
      nodes.push(node);
      if (childCount > 0) parseChildren(nodeId, childCount);
    }
  };
  parseChildren(rootId, rootCount);
  if (cursor !== values.length) throw new Error('Réponse /g_queryTree contient des champs non interprétés');
  return { rootId, nodes };
}

/** Requête /g_queryTree ; `flag` 1 ajoute les valeurs des contrôles de chaque Synth (Server-Command-Reference). */
const nodeTreeCode = (flag) => `var tree, cond = Condition.new, resp;
resp = OSCFunc({ |msg| tree = msg; cond.test = true; cond.signal }, '/g_queryTree.reply', ~mxServer.addr).oneShot;
~mxServer.sendMsg('/g_queryTree', 0, ${flag});
SystemClock.sched(5, { cond.test = true; cond.signal; nil });
cond.wait;
resp.free;
if(tree.isNil) { Error("Pas de réponse /g_queryTree").throw };
"[" ++ tree.drop(1).collect { |v| if(v.isKindOf(String) or: { v.isKindOf(Symbol) }) { v.asString.asCompileString } { v.asString } }.join(",") ++ "]"`;

/**
 * Cycle de vie du moteur (sclang + scsynth) et unique point de mutation de la session.
 *
 * États : stopped → starting → waitingTimox → starting → restoring → running ; running → waitingTimox → running ;
 * arrêt inattendu de sclang ou de scsynth → failed (session.json inchangé).
 * Événements : `state` (EngineState), `session` ({ session, generation }), `runtime`, `meter`
 * (alimentés par MeterRelay depuis le récepteur OSC).
 *
 * Chaque démarrage possède un contexte (`ctx`) : sclang, récepteur OSC, file, processus
 * inscrits, surveillance. Un démarrage périmé (abandonné après une panne) libère ce qu'il
 * a créé et ne modifie jamais l'état.
 */
class StaleBoot extends Error {}

export class EngineProcess extends EventEmitter {
  #verifyPorts;
  #vstExtensionResolver;
  #store;
  #processes;
  #langFactory;
  #listenerFactory;
  #resolveScsynth;
  #watchMs;
  #timoxVasio;
  #audioDevice;
  #windows;
  #virtual;

  #tvInfo = null;
  #routing = { master: null, cue: null, feeds: {}, error: null };
  #routingRun = null;
  #fixedInputs = null;
  #bootInputs = null; // capacité demandée au lancement de scsynth
  #audioClock = null;
  #scDir;
  #langPort;
  #journal;
  #askTimeoutMs;
  #sizing;
  #status = 'stopped';
  #error = null;
  #scsynthPid = null;
  #models = { Compander: true, CompanderD: false, FaustRMS: false };
  #session;
  #generation = 0;
  #measurements;
  #vst;
  #meterIds = new Map();
  #nextMeterId = 0;
  #ctx = null;
  #abortBoot = null;
  #cleanup = Promise.resolve();
  #transition = false;
  #transaction;
  #runtime = null;
  #recordingsDir = null;
  // Enregistreurs de couloir en cours (étape → fichier) et dernier fichier écrit par étape.
  #offline = null;
  #renderErrors = new Map();
  #laneRecordings = new Map();
  #laneRecordFiles = new Map();
  #laneRecordSeq = 0;
  #laneRecordStops = new Map();
  #laneRecordTimer = null;

  constructor({
    store,
    langFactory = defaultLangFactory,
    registry,
    dataDir,
    listenerFactory = () => new OscListener(),
    resolveScsynth = resolveScsynthWindows,
    isAlive = (pid) => {
      try {
        process.kill(pid, 0);
        return true;
      } catch (e) {
        return e.code === 'EPERM';
      }
    },
    killProcess = (pid) => process.kill(pid, 'SIGTERM'),
    verifyPorts = verifyOscPorts,
    watchIntervalMs = 1000,
    langPort = DEFAULT_LANG_PORT,
    askTimeoutMs = 30_000,
    apiUrl = process.env.SCMIXER_TIMOXVASIO_URL || DEFAULT_TIMOXVASIO_URL,
    timoxVasioEngineExe = process.env.SCMIXER_TIMOXVASIO_ENGINE_EXE || DEFAULT_TIMOXVASIO_ENGINE_EXE,
    scDir = DEFAULT_SC_DIR,
    timoxVasio,
    windowsAudio = null,
    audioDevice = AUDIO_DEVICE,
    impulseRenderer = createImpulseRenderer(),
    vstDirectory,
    vstProbe,
    vstExtensionResolver = resolveVstExtension,
    sizing = DEFAULT_SIZING,
    recordingsDir = null,
    // Entrées de scsynth imposées au lieu du canal le plus haut de la session (bancs de test, diagnostic).
    fixedInputChannels = null,
  }) {
    super();
    this.#audioDevice = audioDevice;
    this.#fixedInputs = fixedInputChannels;
    this.#sizing = Object.freeze({ maxSourceWidth: sizing.maxSourceWidth, maxSources: sizing.maxSources });
    computeServerOptions(this.#sizing); // valide le dimensionnement dès la construction
    this.#verifyPorts = verifyPorts;
    this.vstCatalog = new VstCatalog({
      dataDir,
      defaultDirectories: vstDirectory ? [vstDirectory] : undefined,
      probe: vstProbe,
      onChange: (data) => this.emit('vstCatalog.changed', data),
    });
    this.#vstExtensionResolver = vstExtensionResolver;
    this.#store = store;
    this.#processes = new ProcessSupervisor({
      registry: registry ?? new ProcessRegistry({ dataDir }),
      isAlive,
      kill: killProcess,
    });
    this.#langFactory = langFactory;
    this.#listenerFactory = listenerFactory;
    this.#resolveScsynth = resolveScsynth;
    this.#watchMs = watchIntervalMs;
    this.#langPort = langPort;
    this.#askTimeoutMs = askTimeoutMs;
    this.#timoxVasio =
      timoxVasio ??
      new TimoxVasioClient({ apiUrl, registry: this.#processes.registry, engineExe: timoxVasioEngineExe });
    this.#timoxVasio.on?.('routingError', (message) => this.#journalAppend('timoxVasio', message));
    this.#timoxVasio.on?.('routingReady', () => {
      const ctx = this.#ctx;
      if (!ctx) return;
      this.#journalAppend('timoxVasio', 'Buffers ASIO ouverts · routage disponible');
      if (ctx.routesPending) this.#applyRoutes(ctx, ctx.activation);
    });
    this.#windows = windowsAudio;
    this.#virtual = this.#timoxVasio;
    if (windowsAudio) {
      this.#switchAudio();
      windowsAudio.on('probe', () => this.emit('state', this.state()));
    }
    this.#scDir = scDir;
    this.#measurements = new Measurements(
      {
        ctx: () => this.#ctx,
        running: () => this.#status === 'running',
        session: () => this.#session,
        runtime: () => this.runtime(),
        audioClock: () => this.#audioClock,
        scDir: () => this.#scDir,
        serverOptions: () => this.#serverOptions(),
        sizingOptions: () =>
          computeServerOptions({
            ...this.#sizing,
            outputChannels: this.#timoxVasio.outputChannels,
            inputChannels: this.#bootInputs ?? inputChannelsNeeded(this.#session),
          }),
        serialize: (fn) => this.#serializeMutation(fn),
        applyMutation: (fn) => this.#applyMutation(fn),
        notRunning: (message) => this.#notRunning(message),
        journal: (stream, text) => this.#journalAppend(stream, text),
        diagnostic: (code) => this.diagnostic(code),
        nodeTree: () => this.nodeTree(),
        vstInserts: (id) => this.vstInserts(id),
        inputDevice: () => this.cachedInputDevice(),
        emit: (event, payload) => this.emit(event, payload),
      },
      impulseRenderer,
    );
    this.#transaction = new MutationTransaction({
      ctx: () => this.#ctx,
      session: () => this.#session,
      sizing: () => this.#sizing,
      meterIds: () => this.#meterIds,
      nextMeterId: () => this.#nextMeterId,
      assertMutable: () => this.#assertMutable(),
      notRunning: (message) => this.#notRunning(message),
      failInternal: (error) => this.#failInternal(error),
      restoreVst: (ctx, session, strictId) => this.#vst.restore(ctx, session, strictId),
      beatOff: (ctx) => this.#beatOff(ctx),
      acceptLaneSpectrum: (ctx, wanted, reply) => this.#acceptLaneSpectrum(ctx, wanted, reply),
      save: (session) => this.#store.save(session),
      validateAudio: (session) => this.#timoxVasio.validate?.(session),
      inputCapacity: () => (this.#timoxVasio === this.#windows ? null : this.#bootInputs),
      commit: (session, { ctx, meterIds, nextMeterId, portsChanged }) => {
        const alive = new Set(session.sources.map((s) => s.id));
        for (const id of [...meterIds.keys()]) if (!alive.has(id)) meterIds.delete(id);
        for (const id of ctx.viz?.keys() ?? []) if (!alive.has(id)) ctx.viz.delete(id);
        // Un point dont le couloir ou l'étape a disparu (ou n'est plus mesurable) sort de l'ensemble.
        for (const point of ctx.laneSpectrum ?? [])
          if (spectrumPointProblem(session.lanes, point, session.sources)) ctx.laneSpectrum.delete(point);
        this.#meterIds = meterIds;
        this.#nextMeterId = nextMeterId;
        const previous = this.#session;
        this.#commitSession(session);
        // Les routes vers les entrées de scsynth attendent que TimoxVasio ait activé ces entrées.
        const routesChanged = routingChanged(previous, session);
        const activateInputs =
          portsChanged &&
          (!isDeepStrictEqual(expectedInputChannels(previous), expectedInputChannels(session)) ||
            !isDeepStrictEqual(previous.outputChannels, session.outputChannels));
        if (activateInputs) {
          const before = expectedInputChannels(previous);
          const after = expectedInputChannels(session);
          const added = after.filter((n) => !before.includes(n));
          const removed = before.filter((n) => !after.includes(n));
          this.#journalAppend(
            'timoxVasio',
            `Publication scsynth PID ${this.#scsynthPid} · entrées ajoutées ${added.join(', ') || '—'} · retirées ${removed.join(', ') || '—'}`,
          );
        }
        if (activateInputs) this.#activateInputs(ctx, session);
        if (!activateInputs) {
          try {
            this.#timoxVasio.updateRouting?.(session, this.#scsynthPid);
          } catch (error) {
            this.#journalAppend('timoxVasio', error.message);
          }
        }
        if (routesChanged || (activateInputs && ctx.routesPending)) {
          ctx.routesPending = true;
          this.#applyRoutes(ctx, ctx.activation);
        }
      },
    });
    this.#vst = new VstRack({
      ctx: () => this.#ctx,
      running: () => this.#status === 'running',
      session: () => this.#session,
      sessionCopy: () => this.session(),
      serialize: (fn) => this.#serializeMutation(fn),
      assertMutable: () => this.#assertMutable(),
      notRunning: (message) => this.#notRunning(message),
      journal: (stream, text) => this.#journalAppend(stream, text),
      invalidate: (target) => this.#measurements.invalidate(target),
      emit: (event, payload) => this.emit(event, payload),
      catalog: () => this.vstCatalog,
      persist: (next) => {
        const updated = materialize(next, this.#session);
        this.#store.save(updated);
        this.#commitSession(updated);
      },
    });
    this.#journal = new EngineJournal({
      logFile: dataDir ? path.join(dataDir, 'logs', 'sclang.log') : null,
      onLine: (line) => this.emit('log', line),
    });
    this.#session = store.load();
    if (store.discarded) this.#journalAppend('service', store.discarded);
    /** Enregistrement WAV de la sortie Master ; commandes par la file sclang, sans modifier la session. */
    this.recorder = new Recorder({ run: (code) => this.diagnostic(code), dir: recordingsDir });
    this.#recordingsDir = recordingsDir;
    this.analyzer = new Analyzer({ run: (code) => this.diagnostic(code) });
  }

  get masterRenderLane() {
    return this.#offline?.master ? this.#offline.laneId : null;
  }

  #mixerSession;
  #mixerCheck;
  #readMixerCheck() {
    if (this.#session && this.#mixerSession !== this.#session) {
      const review = portableReview(this.#session);
      this.#mixerCheck = { strips: review.columns.length, problems: review.problems ?? [] };
      this.#mixerSession = this.#session;
    }
    return this.#mixerCheck;
  }

  state() {
    return {
      mixerCheck: this.#readMixerCheck(),
      ...(this.masterRenderLane && {
        masterRenderLane: this.masterRenderLane,
        masterRenderProgress: this.#offline.progress,
        runningLaneTakes: Array.from(this.#laneRecordings.values(), ({ laneId, stepId, file }) => ({
          laneId,
          stepId,
          name: path.basename(file),
        })),
      }),
      ...(this.#windows && {
        audioSelection: { ...this.#windows.choice, ...this.#windows.info, probing: !!this.#windows.pending },
      }),
      status: this.#status,
      panic: this.#ctx?.panic === true,
      error: this.#error,
      scsynthPid: this.#scsynthPid,
      expectedInputChannels: expectedInputChannels(this.#session),
      openInputChannels: this.#bootInputs,
      inputLatencyMs: null,
      outputLatencyMs: null,
      ...(this.#timoxVasio.backend ? { audioBackend: this.#timoxVasio.backend } : {}),
      timoxVasio: this.#tvInfo
        ? { ...this.#tvInfo }
        : {
            apiUrl: this.#timoxVasio.apiUrl,
            apiVersion: null,
            hostPid: null,
            launchedByEngine: false,
            physicalDriverId: null,
            state: null,
          },
      audioClock: this.#audioClock ? { ...this.#audioClock } : null,
      routing: { ...this.#routing, feeds: { ...this.#routing.feeds } },
      models: { ...this.#models },
    };
  }

  /** Session courante (copie profonde). */
  session() {
    return structuredClone(this.#session);
  }

  #switchAudio() {
    const { driver, backend } = this.#windows.choice;
    this.#timoxVasio = driver || backend === 'wasapi' ? this.#windows : this.#virtual;
    this.#audioDevice = driver ? 'ASIO : ' + driver : AUDIO_DEVICE;
    this.#bootInputs = null;
    this.#audioClock = null;
    this.#tvInfo = null;
    this.#routing = { master: null, cue: null, feeds: {}, error: null };
  }

  #exclusiveProgram() {
    const executable = path.resolve(this.#scDir, 'wasapi-exclusive', 'scsynth.exe');
    if (!fs.statSync(executable, { throwIfNoEntry: false })?.isFile())
      throw new ApiError(
        'VALIDATION',
        400,
        'WASAPI exclusif · scsynth dédié introuvable. Installez la version Windows complète de SCMixer.',
      );
    return executable;
  }

  async audio(action, driver, only, choice) {
    if (!this.#windows) throw new ApiError('VALIDATION', 400, 'Sélection audio réservée à Windows.');
    if (action === 'cancel') {
      this.#windows.cancel();
      return this.state();
    }
    if (this.#transition || !['stopped', 'failed'].includes(this.#status))
      throw busy('Arrêtez le moteur avant de changer de pilote.');
    this.#transition = Symbol();
    try {
      await this.#cleanup;
      if (action === 'wasapi-list') return await this.#windows.listWasapi();
      if (action === 'list') return { drivers: await this.#windows.list() };
      if (action === 'inspect' || action === 'panel') return await this.#windows.inspect(driver, action === 'panel');
      if (choice?.backend === 'wasapi' && choice.mode === 'exclusive') this.#exclusiveProgram();
      await this.#windows.select(choice ?? { driver, only });
      this.#switchAudio();
      this.#setStatus('stopped');
      this.emit('audioDevice');
      return this.state();
    } catch (error) {
      this.#journalAppend('service', 'Audio Windows · ' + error.message);
      throw error;
    } finally {
      this.#transition = false;
    }
  }

  cachedInputDevice() {
    return (
      this.#timoxVasio.cachedInputDevice?.() ?? {
        inputChannelCount: null,
        pairAlignment: 'any',
        applicationByChannel: {},
      }
    );
  }

  /** Paires historiques et canaux individuels annoncés par le périphérique choisi. */
  async physicalOutputs() {
    if (this.#windows && this.#timoxVasio === this.#windows) {
      // La sonde Windows a déjà lu la capacité lors de la sélection/préparation.
      // Ne pas réouvrir un pilote actif, ni utiliser la limite DJ de outputChannels.
      const count = this.#windows.pending ? 0 : this.#windows.info?.outputs;
      const channels =
        Number.isSafeInteger(count) && count > 0
          ? Array.from({ length: Math.min(count, MAX_CHANNELS) }, (_, i) => i + 1)
          : [];
      return { driverId: null, driverName: null, pairs: [], channels };
    }
    if (!this.#timoxVasio.physicalOutputs) return { driverId: null, driverName: null, pairs: [], channels: [] };
    return this.#timoxVasio.physicalOutputs();
  }

  /** Applications clientes de TimoxVasio pouvant alimenter une source. */
  async applications() {
    if (!this.#timoxVasio.applications) return [];
    return this.#timoxVasio.applications();
  }

  /**
   * Routes de SCMixer dans TimoxVasio : Master/Cue vers les paires physiques choisies, applications vers les
   * entrées des sources qu'elles alimentent. Un échec n'arrête pas le moteur : il est journalisé et exposé dans
   * state().routing.error ; une paire disparue est « missing », une application absente laisse sa source « waiting ».
   */
  #applyRoutes(ctx, after = null) {
    if (!this.#timoxVasio.applyRoutes || !this.#scsynthPid) return Promise.resolve();
    const run = Promise.all([this.#routingRun, after]).then(async ([, confirmed]) => {
      if (this.#ctx !== ctx || confirmed === false || after !== (ctx.activation ?? null)) return;
      // Une demande en attente est consommée une seule fois, quand les buffers sont disponibles.
      // Les autres appels déjà en file ne relisent pas la même session.
      if (!ctx.routesPending || this.#timoxVasio.routesReady === false) return;
      ctx.routesPending = false;
      // Session lue à l'exécution : une application demandée plus tôt prend la dernière session confirmée.
      const session = this.#session;
      try {
        const status = await this.#timoxVasio.applyRoutes(session, this.#scsynthPid);
        if (this.#ctx !== ctx) return;
        this.#routing = { feeds: {}, ...status, error: null };
        for (const output of ['master', 'cue'])
          if (status[output] === 'missing')
            this.#journalAppend(
              'timoxVasio',
              `Sortie ${output === 'master' ? 'Master' : 'Cue'} : la paire physique ${session.outputDestinations[output]} est absente de TimoxVasio`,
            );
        for (const [inputId, state] of Object.entries(status.feeds ?? {}))
          if (state === 'waiting')
            this.#journalAppend('timoxVasio', `Entrée ${inputId} : en attente de son application dans TimoxVasio`);
      } catch (error) {
        if (this.#ctx !== ctx) return;
        this.#routing = { master: null, cue: null, feeds: {}, error: error.message };
        this.#journalAppend('timoxVasio', 'Routes TimoxVasio : ' + error.message);
      }
      this.emit('state', this.state());
      this.#routingChanged();
    });
    this.#routingRun = run;
    return run;
  }

  async inputDevice() {
    return this.#timoxVasio.inputDevice?.(this.#scsynthPid) ?? this.cachedInputDevice();
  }

  /** Routage lu dans TimoxVasio par le moteur (V7) : l'interface ne s'adresse plus à TimoxVasio. */
  async routing() {
    if (!this.#timoxVasio.routingState) throw new ApiError('ENGINE_NOT_READY', 503, 'Routage TimoxVasio indisponible.');
    return { processId: this.#scsynthPid ?? null, state: await this.#timoxVasio.routingState() };
  }

  #routingRevision = 0;
  // Annonce un changement du routage fait par SCMixer. Un changement fait dans l'interface TimoxVasio
  // ne s'annoncera qu'avec les événements de TimoxVasio (V11).
  #routingChanged() {
    this.#routingRevision += 1;
    this.emit('routing.changed', { id: 'routing', revision: this.#routingRevision });
  }

  vizIndex(id) {
    return this.#ctx?.viz?.get(id) ?? null;
  }

  #activateInputs(ctx, session) {
    const published = this.#publishTimoxInputs(session)
      .then(() => true)
      .catch((error) => {
        if (ctx.activation === published && this.#ctx === ctx) {
          this.#journalAppend('timoxVasio', 'Publication ASIO non envoyée : ' + error.message);
        }
        return false;
      });
    ctx.activation = published;
  }

  async #publishTimoxInputs(session) {
    if (!this.#timoxVasio.publishInputs) return;
    const inputs = expectedInputChannels(session);
    if (inputs.length === 0) {
      await this.#timoxVasio.publishInputs(session, this.#scsynthPid);
      return;
    }
    const channels = inputs.join(', ');
    this.#journalAppend('timoxVasio', `publication des entrées ${channels} de scsynth PID ${this.#scsynthPid}`);
    await this.#timoxVasio.publishInputs(session, this.#scsynthPid);
    this.#journalAppend(
      'timoxVasio',
      `déclaration ASIO envoyée · entrées ${channels} · Master ${session.outputChannels.master}–${session.outputChannels.master + 1} · Cue ${session.outputChannels.cue}–${session.outputChannels.cue + 1}`,
    );
  }

  /** Récepteur OSC de la session moteur en cours (null moteur arrêté) ; sert au relais de mesures. */
  get oscListener() {
    return this.#ctx?.listener ?? null;
  }

  /** Dernier statut runtime reçu de sclang (null moteur arrêté ou avant la première mesure). */
  runtime() {
    return this.#runtime ? { ...this.#runtime } : null;
  }

  /** Source associée à un identifiant de vumètre, ou undefined. */
  resolveSourceId(meterId) {
    for (const [sourceId, id] of this.#meterIds) if (id === meterId) return sourceId;
    return undefined;
  }

  #setStatus(status, error = null) {
    this.#status = status;
    if (status !== 'running') {
      this.#measurements.dispose();
    }
    this.#error = error;
    if (status === 'stopped' || status === 'failed') {
      this.#timoxVasio.clearRouting?.();
      this.#endLaneRecordings(null);
    }
    this.#journalAppend('service', error ? `moteur ${status} : ${error}` : `moteur ${status}`);
    this.emit('state', this.state());
  }

  #rebuildMeterIds() {
    this.#meterIds = new Map(this.#session.sources.map((s, i) => [s.id, i]));
    this.#nextMeterId = this.#session.sources.length;
  }

  #commitSession(session) {
    const previous = this.#session;
    this.#session = session;
    this.#generation += 1;
    const updated = [
      ...new Set([...previous.sources, ...session.sources].map((source) => source.id)),
      ...Object.keys(session.outputs),
    ].filter((id) => {
      if (Object.hasOwn(session.outputs, id)) return !isDeepStrictEqual(previous.outputs[id], session.outputs[id]);
      return !isDeepStrictEqual(
        previous.sources.find((s) => s.id === id),
        session.sources.find((s) => s.id === id),
      );
    });
    for (const target of updated) this.#measurements.invalidate(target);
    // Un objet modifié s'annonce par <objet>.changed { id, revision } ; la révision est la génération de session.
    const revision = this.#generation;
    for (const id of updated) {
      const kind = Object.hasOwn(session.outputs, id) ? 'outputs.changed' : 'sources.changed';
      const removed = kind === 'sources.changed' && !session.sources.some((s) => s.id === id);
      this.emit(kind, removed ? { id, revision, removed } : { id, revision });
    }
    for (const { lane, ...change } of laneChanges(previous, session)) {
      const target = lane?.sourceId ?? lane?.outputId;
      if (target && !updated.includes(target)) this.#measurements.invalidate(target);
      this.emit('lanes.changed', change);
    }
    if (this.#offline && !this.#laneRecordingSurvives(this.#offline, session)) this.#offline.controller.abort();
    this.#endLaneRecordings((recording) => !this.#laneRecordingSurvives(recording, session));
    if (this.#laneRecordings.size) this.#confirmLaneRecordings();
    this.emit('session', { session: structuredClone(session), generation: this.#generation });
  }

  #journalAppend(stream, text) {
    this.#journal.append(stream, text);
  }

  /** Lignes du journal de numéro strictement supérieur à `after` (toutes si 0), dans l'ordre. */
  log(after = 0) {
    return this.#journal.read(after);
  }

  /** Options de scsynth calculées pour le dimensionnement et la fréquence d'échantillonnage du démarrage. */
  #serverOptions() {
    return computeServerOptions({
      ...this.#sizing,
      sampleRate: this.#audioClock.sampleRate,
      outputChannels: this.#timoxVasio.outputChannels,
      inputChannels: this.#bootInputs ?? inputChannelsNeeded(this.#session),
    });
  }

  #bootSource(relayPort, vstExtension) {
    const { sampleRate, bufferFrames } = this.#audioClock;
    const options = this.#serverOptions();
    const tokens = {
      __MX_NUM_INPUTS__: String(options.numInputBusChannels),
      __MX_NUM_OUTPUTS__: String(options.numOutputBusChannels),
      __MX_NUM_AUDIO_BUSES__: String(options.numAudioBusChannels),
      __MX_WIRE_BUFS__: String(options.numWireBufs),
      __MX_MAX_NODES__: String(options.maxNodes),
      __MX_MEM_SIZE_KB__: String(options.memSize),
      __MX_BLOCK_SIZE__: String(options.blockSize),
      __MX_SYNTHDEF_TIMEOUT__: String(SYNTHDEF_TIMEOUT_SECONDS),
      __MX_SC_DIR__: fwd(SC_DIR),
      __MX_VST_DIR__: vstExtension ? JSON.stringify(fwd(vstExtension)) : 'nil',
      __MX_ONLY__: this.#windows?.choice.only ? '\\' + this.#windows.choice.only : 'nil',
      __MX_DEVICE__: this.#audioDevice,
      __MX_EXCLUSIVE_PROGRAM__:
        this.#timoxVasio.backend === 'wasapi' && this.#windows.choice.mode === 'exclusive'
          ? JSON.stringify(fwd(this.#exclusiveProgram()))
          : 'nil',
      __MX_WASAPI__:
        this.#timoxVasio.backend === 'wasapi'
          ? JSON.stringify([this.#windows.info.inputName, this.#windows.info.outputName])
          : 'nil',
      __MX_SAMPLE_RATE__: String(sampleRate),
      __MX_BUFFER__: String(bufferFrames),
      __MX_RELAY_PORT__: String(relayPort),
    };
    let source = fs.readFileSync(path.join(SC_DIR, 'engine.scd'), 'utf8');
    for (const [token, value] of Object.entries(tokens)) {
      if (!source.includes(token)) throw new Error(`Jeton ${token} absent de engine.scd`);
      source = source.replaceAll(token, () => value);
    }
    return source;
  }

  async start() {
    if (this.#status === 'running') return this.state();
    if (this.#transition || ['starting', 'waitingTimox', 'restoring', 'stopping'].includes(this.#status)) {
      throw busy("Le moteur change d'état ; réessayer une fois la transition terminée.");
    }
    const transition = Symbol();
    this.#transition = transition;
    try {
      const lanes = silentLanes(this.#session.lanes);
      const sources = silentSources(this.#session.sources);
      if (!isDeepStrictEqual(lanes, this.#session.lanes) || !isDeepStrictEqual(sources, this.#session.sources))
        this.#commitSession(materialize({ ...this.#session, sources, lanes }, this.#session));
      // Une session persistée au-delà du dimensionnement ne peut pas être restaurée : refus avant tout démarrage.
      assertSessionFitsSizing(this.#session, this.#sizing);
      await this.#cleanup;
      await this.#processes.recoverOrphans();
      // TimoxVasio supervisé puis horloge imposée, lues à chaque démarrage ; aucune surveillance ensuite.
      // L'hôte et son transport ne sont jamais arrêtés par le moteur (voir TimoxVasioClient).
      await this.#verifyPorts([this.#langPort, SERVER_PORT]);
      this.#tvInfo = null;
      this.#routing = { master: null, cue: null, feeds: {}, error: null };
      if (this.#timoxVasio.backend === 'wasapi' && this.#windows.choice.mode === 'exclusive') {
        this.#exclusiveProgram();
        this.#journalAppend('service', 'WASAPI exclusif · démarrage du scsynth dédié');
      }
      const { audioClock: clock, info } = await this.#timoxVasio.prepare();
      if (this.#windows) this.emit('audioDevice');
      this.#timoxVasio.validate?.(this.#session);
      this.#tvInfo = info;
      this.#audioClock = { sampleRate: clock.sampleRate, bufferFrames: clock.bufferFrames };
      // Le nombre demandé à TimoxVasio est identique à celui passé à scsynth.
      this.#bootInputs =
        this.#timoxVasio.inputs ??
        this.#fixedInputs ??
        (this.#timoxVasio.prepareChannels ? MAX_CHANNELS : inputChannelsNeeded(this.#session));
      if (info.state === 'stopped') {
        this.#journalAppend(
          'timoxVasio',
          'Horloge TimoxVasio disponible, transport arrêté : lancement de scsynth pour attacher ses ports.',
        );
      }
      this.#setStatus('starting');
      const ctx = { lang: null, listener: null, queue: null, procs: [], watcher: null };
      this.#ctx = ctx;
      const abort = new Promise((_, reject) => {
        this.#abortBoot = reject;
      });
      abort.catch(() => {});
      try {
        await Promise.race([this.#boot(ctx), abort]);
      } catch (e) {
        if (this.#ctx === ctx) this.#failInternal(e);
        if (e instanceof ApiError || e instanceof StaleBoot) throw e;
        throw new ApiError('SC_COMMAND_FAILED', 502, `Démarrage du moteur impossible : ${e?.message ?? e}`);
      } finally {
        this.#abortBoot = null;
      }
      return this.state();
    } catch (error) {
      if (this.#timoxVasio === this.#windows && !this.#ctx && this.#status !== 'failed')
        this.#setStatus('failed', error.message);
      throw error;
    } finally {
      if (this.#transition === transition) this.#transition = false;
    }
  }

  /** Vérifie, après chaque attente, que ce démarrage est toujours le démarrage courant. */
  async #alive(ctx) {
    if (this.#ctx === ctx) return;
    // Démarrage périmé : libère ce qu'il a créé, sans toucher à l'état.
    await this.#release(ctx, false).catch(() => {});
    throw new StaleBoot('Démarrage abandonné');
  }

  /** Appel sclang avec délai : une réponse qui n'arrive pas fait échouer le démarrage. */
  async #ask(ctx, code) {
    let timer;
    const timeout = new Promise((_, reject) => {
      timer = setTimeout(
        () => reject(new Error(`sclang n'a pas répondu en ${this.#askTimeoutMs} ms`)),
        this.#askTimeoutMs,
      );
    });
    try {
      return await Promise.race([ctx.lang.interpret(code), timeout]);
    } finally {
      clearTimeout(timer);
    }
  }

  async #boot(ctx) {
    this.#rebuildMeterIds();
    ctx.listener = this.#listenerFactory();
    const relay = new MeterRelay(
      (meterId) => this.resolveSourceId(meterId) ?? null,
      (sourceId) => this.#session.sources.find((s) => s.id === sourceId)?.inputs,
    );
    ctx.relay = relay;
    let staleStatuses = 0;
    ctx.listener.on('diagnostic', (message) => {
      if (this.#ctx === ctx) this.#journalAppend('stderr', message);
    });
    ctx.listener.on('message', (message) => {
      if (this.#ctx !== ctx) return;
      if (message.address === '/mx/beat') {
        const [
          point,
          bpm,
          peers,
          attack,
          tick,
          lost,
          sending,
          time,
          mark,
          anchor,
          manual,
          detected,
          phase,
          drift,
          late,
          jitter,
          confidence,
          locked,
          count = 0,
          ...samples
        ] = message.args;
        // Premier état envoyé par ~mxBeatStart avant son acquittement : la configuration en cours fait foi.
        const current = ctx.beat ?? ctx.beatStarting;
        if (current?.point !== point || !Number.isFinite(bpm) || !Number.isInteger(peers)) return;
        if (bpm < 0) return this.#beatOff(ctx, 'point de mesure indisponible');
        const trace = ctx.beatTrace;
        if (trace) {
          if (!trace.received) {
            trace.received = true;
            ctx.tempoLog('Première mesure reçue · ' + point);
          }
          if (['audio', 'publish'].includes(ctx.beat.mode)) {
            trace.attacks += count;
            for (let i = count + 1; i < samples.length; i += 2) {
              trace.peak = Math.max(trace.peak ?? 0, samples[i]);
            }
            if (!trace.signal && trace.peak > 0) {
              trace.signal = true;
              ctx.tempoLog('Signal reçu · crête ' + (20 * Math.log10(trace.peak)).toFixed(1) + ' dBFS');
            }
            if (trace.attacks && trace.attacks === count) ctx.tempoLog('Première attaque détectée');
            if (!trace.summary && time >= 2000) {
              trace.summary = true;
              const level =
                trace.peak == null
                  ? 'Aucune mesure de niveau'
                  : trace.signal
                    ? 'Signal présent'
                    : 'Silence sur les canaux sélectionnés';
              ctx.tempoLog(level + ' · ' + trace.attacks + ' attaque(s) en ' + (time / 1000).toFixed(1) + ' s');
            }
            const phase = lost
              ? 'Signal perdu'
              : manual
                ? 'Grille confirmée'
                : locked
                  ? 'Tempo verrouillé'
                  : detected > 0
                    ? 'Tempo estimé'
                    : 'Recherche';
            if (trace.phase !== phase) {
              trace.phase = phase;
              const rate = locked ? bpm : detected;
              ctx.tempoLog(
                phase +
                  (!lost && rate > 0 ? ' · ' + rate.toFixed(2) + ' BPM' : '') +
                  ' · confiance ' +
                  (confidence ?? 0) +
                  ' %',
              );
            }
          }
        }
        ctx.beatLast = {
          ...current,
          bpm,
          peers,
          time,
          mark,
          anchor,
          manual: !!manual,
          jitterMs: Number.isFinite(jitter) ? jitter : null,
          confidence: confidence ?? 0,
          locked: !!locked,
          attacks: samples.slice(0, count),
          wave: samples.slice(count),
          detectedBpm: detected || null,
          phaseMs: Number.isFinite(phase) ? phase : null,
          driftMsMin: Number.isFinite(drift) ? drift : null,
          midiLateMs: Number.isFinite(late) ? late : null,
          attack: !!attack,
          tick: !!tick,
          lost: !!lost,
          sending: !!sending,
        };
        this.emit('meter', { type: 'laneBeat', data: ctx.beatLast });
        return;
      }
      if (message.address === '/viz') {
        const [id, tap, phase] = message.args;
        const index = this.vizIndex(id);
        if (index !== null) this.emit('viz', { index, tap, phase, args: message.args });
        return;
      }
      if (message.address === '/mx/vst-crash') {
        ctx.vst?.crashed(String(message.args[0]));
        return;
      }
      if (
        ['/mx/lane-loudness', '/mx/lane-spectrum'].includes(message.address) &&
        !ctx.laneSpectrum?.has(message.args?.[0])
      )
        return;
      const event = relay.handle(message);
      if (!event) return;
      if (event.type === 'engineRuntimeChanged') {
        this.#runtime = event.data;
        this.emit('runtime', event);
        // scsynth traite ses commandes au rythme des appels audio : s'il ne répond plus à /status, il ne
        // reçoit plus d'audio. Un retard isolé (sclang occupé) ne compte pas ; trois statuts de suite, si.
        staleStatuses = event.data.scsynthReplyAgeMs > SCSYNTH_STALL_MS ? staleStatuses + 1 : 0;
        if (!staleStatuses) ctx.vst?.markServerResponse(false);
        if (staleStatuses >= SCSYNTH_STALL_STATUSES && ctx.vst?.markServerResponse(true)) {
          staleStatuses = 0;
          return;
        }
        if (staleStatuses >= SCSYNTH_STALL_STATUSES && this.#status === 'running') {
          const seconds = Math.round(event.data.scsynthReplyAgeMs / 1000);
          this.#failInternal(
            new Error(
              `scsynth ne répond plus depuis ${seconds} s : il ne reçoit plus d'audio ` +
                '(client TimoxVasio arrêté, par exemple après un redémarrage de TimoxVasio). Redémarrer le moteur.',
            ),
          );
        }
      } else {
        if (event.type === 'laneGainReduction') {
          const { owner, stage, band, reductionDb } = event.data;
          const lane = owner && this.#session.lanes.find((l) => l.sourceId === owner || l.outputId === owner);
          const target = owner ? lane?.steps.find((s) => !s.custom && s.stage === stage)?.id : stage;
          if (!target) return;
          event.data = { target, band, reductionDb };
        }
        if (event.type === 'masterSpectrum' && this.analyzer.state().state !== 'running') return;
        if (event.type === 'laneSpectrum' && !ctx.laneSpectrum?.has(event.data.point)) return;
        if (event.type === 'laneSpectrumPlacement') {
          if (!ctx.laneSpectrum?.size) return;
          return this.#acceptLaneSpectrum(ctx, ctx.laneSpectrum, event.data.reply, true);
        }
        this.emit('meter', event);
      }
    });
    const relayPort = await ctx.listener.start();
    await this.#alive(ctx);
    const includePaths = [path.join(SC_DIR, 'plugins')];
    ctx.vstExtension = this.#vstExtensionResolver();
    if (ctx.vstExtension) includePaths.push(ctx.vstExtension);
    const writeLog = this.#journal.openRun();
    ctx.tempoLog = (text) => writeLog('service', 'Tempo · ' + text);
    writeLog(
      'stdout',
      `MX-SIZING ${JSON.stringify({ ...this.#sizing, sampleRate: this.#audioClock.sampleRate, ...this.#serverOptions() })}`,
    );
    const onOutput = (stream, text) => {
      writeLog(stream, text);
      const m = /PortAudio failed[^\r\n]*|could not initialize audio/.exec(String(text));
      if (m) ctx.audioCause = ctx.audioCause ? `${ctx.audioCause} ; ${m[0]}` : m[0];
      // Échec annoncé par engine.scd (garde de démarrage, graphe) : la vraie cause remplace l'attente d'un délai.
      const fail = /MX-ENGINE-FAIL ([^\r\n]*)/.exec(String(text));
      if (fail && !ctx.engineFail) {
        ctx.engineFail = fail[1];
        this.#onFailure(ctx, new Error(`sclang a refusé le démarrage : ${fail[1]}`));
      }
    };
    const lang = await this.#langFactory({ includePaths, langPort: this.#langPort, scDir: this.#scDir, onOutput });
    ctx.lang = lang;
    lang.on('exit', (code) => this.#onLangExit(ctx, code));
    await this.#alive(ctx);
    ctx.queue = new CommandQueue({ lang, listener: ctx.listener });
    const sclang = lang.process;
    if (!sclang?.pid) throw new Error('PID de sclang introuvable');
    this.#register(ctx, {
      role: 'sclang',
      pid: sclang.pid,
      command: [sclang.spawnfile, ...(sclang.spawnargs ?? []).slice(1)].join(' '),
    });

    if (this.#timoxVasio.prepareChannels) {
      const { numInputBusChannels: inputs, numOutputBusChannels: outputs } = this.#serverOptions();
      this.#journalAppend(
        'timoxVasio',
        `Réservation ASIO demandée · sclang PID ${sclang.pid} · ${inputs} entrées / ${outputs} sorties`,
      );
      if (!(await this.#timoxVasio.prepareChannels(sclang.pid, inputs, outputs)))
        throw new ApiError('TIMOXVASIO_NOT_READY', 409, 'Capacité ASIO non confirmée.');
      await this.#alive(ctx);
      this.#journalAppend(
        'timoxVasio',
        'Capacité ASIO préparée pour scsynth · ' + inputs + ' entrées / ' + outputs + ' sorties',
      );
    }
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'scmixer-engine-'));
    try {
      const file = path.join(dir, 'engine.scd');
      fs.writeFileSync(file, this.#bootSource(relayPort, ctx.vstExtension), 'utf8');
      await lang.executeFile(fwd(file));
    } finally {
      fs.rmSync(dir, { recursive: true, force: true });
    }
    await this.#alive(ctx);

    // Identification et inscription de scsynth dès son apparition, avant l'attente de disponibilité.
    const [launcherPid, serverPort, serverExecutable] = await this.#waitServerProcess(ctx);
    let found;
    try {
      found = await this.#resolveScsynth({
        launcherPid,
        sclangPid: sclang.pid,
        serverPort,
        serverExecutable,
        device: this.#timoxVasio.backend === 'wasapi' ? this.#windows.info.outputName : this.#audioDevice,
      });
    } catch (error) {
      throw new Error(
        `scsynth n'a pas pu être identifié (lanceur PID ${launcherPid}, sclang PID ${sclang.pid}) : ${error.message}. ` +
          "Aucun processus non identifié n'est arrêté ; vérifier manuellement ces PID.",
      );
    }
    await this.#alive(ctx);
    if (found.launcher)
      this.#register(ctx, {
        role: 'scsynth-launcher',
        pid: found.launcher.processId,
        command: found.launcher.commandLine,
      });
    this.#register(ctx, { role: 'scsynth', pid: found.server.processId, command: found.server.commandLine });
    this.#scsynthPid = found.server.processId;
    this.#startWatcher(ctx);

    if (this.#timoxVasio.publishInputs && this.#session.sources.length > 0) {
      this.#setStatus('waitingTimox');
      await this.#publishTimoxInputs(this.#session);
      await this.#alive(ctx);
      this.#setStatus('starting');
    }
    ctx.routesPending = true;
    await this.#applyRoutes(ctx);
    await this.#waitReady(ctx);
    const [companderD, faustRMS] = await this.#ask(ctx, '[~mxModels[\\CompanderD], ~mxModels[\\FaustRMS]]');
    await this.#alive(ctx);
    const models = { Compander: true, CompanderD: Boolean(companderD), FaustRMS: Boolean(faustRMS) };
    if (!isDeepStrictEqual(this.#models, models)) {
      this.#models = models;
      this.emit('parameterModelsChanged', models);
    }

    this.#setStatus('restoring');
    const warmResponse = this.#measurements
      .warm()
      .catch((error) => this.#journalAppend('service', 'Préchauffage de la mesure : ' + error.message));
    await ctx.queue.run(
      [
        applySessionCode(this.#session, this.#meterIds),
        sourceLaneCode(this.#session, null),
        outputLaneCode(this.#session, null),
        variantSessionCode(this.#session),
        laneVstOrderCode(this.#session),
        laneSendCode(this.#session),
        laneSplitterCode(this.#session),
      ]
        .filter(Boolean)
        .join('; '),
    );
    await this.#alive(ctx);
    await this.#vst.restore(ctx, this.#session);
    await warmResponse;
    await this.#alive(ctx);
    this.#setStatus('running');
  }

  #register(ctx, entry) {
    this.#processes.register(ctx.procs, entry);
  }

  async #waitServerProcess(ctx, timeoutMs = this.#askTimeoutMs) {
    const deadline = Date.now() + timeoutMs;
    while (Date.now() < deadline) {
      const [pid, port, exe] = await this.#ask(ctx, '[s.pid, s.addr.port, Server.program.asString]');
      await this.#alive(ctx);
      if (Number.isInteger(pid)) {
        if (port !== SERVER_PORT) throw new Error(`Port serveur inattendu : ${port} (attendu ${SERVER_PORT})`);
        return [pid, port, exe];
      }
      await sleep(100);
    }
    throw new Error("Le serveur SuperCollider n'a pas lancé scsynth dans le délai imparti");
  }

  async #waitReady(ctx, timeoutMs = 60_000) {
    const deadline = Date.now() + timeoutMs;
    while (Date.now() < deadline) {
      const state = await this.#ask(ctx, '~mxBootState');
      await this.#alive(ctx);
      if (state === 1) return;
      if (state === -1) throw new Error('Démarrage du serveur SuperCollider impossible (pilote audio indisponible ?)');
      await sleep(100);
    }
    throw new Error("Le graphe SuperCollider ne s'est pas initialisé dans le délai imparti");
  }

  #startWatcher(ctx) {
    const pid = this.#scsynthPid;
    ctx.watcher = this.#processes.watch(
      pid,
      this.#watchMs,
      () => this.#ctx === ctx && ['starting', 'waitingTimox', 'restoring', 'running'].includes(this.#status),
      () => this.#onFailure(ctx, new Error(`scsynth (PID ${pid}) s'est arrêté`)),
    );
  }

  #onLangExit(ctx, code) {
    if (this.#ctx !== ctx || this.#status === 'stopping' || this.#status === 'stopped') return;
    this.#onFailure(ctx, new Error(`sclang s'est arrêté (code ${code ?? 'inconnu'})`));
  }

  #onFailure(ctx, error) {
    if (this.#ctx !== ctx) return;
    if (ctx.audioCause) error = new Error(`${error.message} (cause audio : ${ctx.audioCause}, voir logs/sclang.log)`);
    if (this.#abortBoot) {
      this.#abortBoot(error);
      return;
    }
    if (this.#status === 'running' || this.#status === 'waitingTimox') this.#failInternal(error);
  }

  #notRunning(message) {
    return new ApiError('ENGINE_NOT_RUNNING', 409, `Le moteur n'est plus disponible : ${message}`);
  }

  /** Passe en failed et libère les ressources ; l'état est publié sans attendre le nettoyage. */
  #failInternal(error) {
    this.analyzer.engineStopped();
    const ctx = this.#ctx;
    this.#ctx = null;
    this.#runtime = null;
    this.#audioClock = null;
    const message = error?.message ?? String(error);
    ctx?.queue?.dispose(this.#notRunning(message));
    this.#setStatus('failed', message);
    if (ctx?.viz?.size) this.emit('vizState');
    this.recorder.engineFailed(message);
    this.#scsynthPid = null;
    this.#cleanup = ctx ? this.#release(ctx, false).catch(() => {}) : Promise.resolve();
  }

  /** Arrête sclang, scsynth et le récepteur, retire les entrées du registre. */
  async #release(ctx, graceful) {
    const { lang, listener, procs, watcher } = ctx;
    ctx.lang = null;
    ctx.queue = null;
    ctx.listener = null;
    ctx.procs = [];
    ctx.watcher = null;
    if (watcher) clearInterval(watcher);
    if (ctx.vst) {
      await ctx.vst
        .dispose()
        .catch((error) => this.#journalAppend('service', `Fermeture de l’hôte VST3 : ${error.message}`));
      this.emit('vstState');
    }
    const scsynth = procs.find((p) => p.role === 'scsynth');
    if (lang && graceful) {
      try {
        await Promise.race([lang.interpret('s.quit'), sleep(3000)]);
      } catch {
        /* sclang peut être mort */
      }
    }
    if (lang) {
      try {
        await lang.quit();
      } catch {
        /* déjà arrêté */
      }
    }
    let problem = null;
    if (scsynth) {
      try {
        await this.#processes.terminate(scsynth);
      } catch (e) {
        problem = e;
      }
    }
    if (!problem) this.#processes.forget(procs);
    if (listener) listener.stop();
    if (problem) throw problem;
  }

  async stop() {
    if (this.#status === 'stopped') return this.state();
    const waitingTimox = this.#status === 'waitingTimox';
    if (!waitingTimox && (this.#transition || ['starting', 'restoring', 'stopping'].includes(this.#status))) {
      throw busy("Le moteur change d'état ; réessayer une fois la transition terminée.");
    }
    const transition = Symbol();
    this.#transition = transition;
    try {
      if (this.#offline) {
        this.#offline.controller.abort();
        await this.#offline.done;
      }
      // Libérer les processus VST avant de demander à scsynth de finaliser le fichier audio.
      if (this.#ctx?.vst) {
        await this.#vst
          .savePrograms()
          .catch((error) => this.#journalAppend('service', 'Dernier état VST3 conservé : ' + error.message));
        const rack = this.#ctx.vst;
        this.#ctx.vst = null;
        await rack
          .dispose()
          .catch((error) => this.#journalAppend('service', `Fermeture de l’hôte VST3 : ${error.message}`));
        this.emit('vstState');
      }
      // Le fichier d'enregistrement est fermé tant que scsynth tourne encore.
      if (this.#status === 'running') {
        try {
          await this.recorder.closeForEngineStop();
        } catch (e) {
          this.#journalAppend('service', `fermeture de l'enregistrement impossible : ${e.message}`);
        }
        if (this.#laneRecordings.size) {
          try {
            await this.#ctx.queue.run('~mxLaneRecordCloseAll.()', { result: true });
          } catch (e) {
            this.#journalAppend('service', `fermeture des enregistreurs de couloir impossible : ${e.message}`);
          }
          this.#endLaneRecordings(null);
        }
      }
      if (this.#status === 'failed') {
        await this.#cleanup;
        this.#setStatus('stopped');
        return this.state();
      }
      const ctx = this.#ctx;
      this.#ctx = null;
      this.#runtime = null;
      this.#audioClock = null;
      this.#setStatus('stopping');
      if (ctx?.viz?.size) this.emit('vizState');
      if (waitingTimox) {
        this.#abortBoot?.(this.#notRunning('attente TimoxVasio annulée'));
        try {
          await this.recorder.closeForEngineStop((code) => ctx.queue.run(code, { result: true }));
        } catch (e) {
          this.#journalAppend('service', `fermeture de l'enregistrement impossible : ${e.message}`);
        }
        this.#timoxVasio.clearRouting?.();
      }
      this.analyzer.engineStopped();
      ctx?.queue?.dispose(this.#notRunning('arrêt en cours'));
      try {
        if (ctx) await this.#release(ctx, true);
      } catch (e) {
        this.#scsynthPid = null;
        this.#setStatus('failed', e.message);
        throw e;
      }
      this.#scsynthPid = null;
      this.#setStatus('stopped');
      return this.state();
    } finally {
      if (this.#transition === transition) this.#transition = false;
    }
  }

  async restart() {
    await this.stop();
    return this.start();
  }

  /**
   * Unique chemin de mutation. `fn(session, { meterIdFor })` renvoie `{ session, code }` ;
   * `meterIdFor(sourceId)` renvoie l'identifiant de vumètre de la source (alloué à la demande,
   * à utiliser pour toute nouvelle source). Le code est exécuté par la file ; seulement après
   * acquittement la session est validée, enregistrée et publiée (`session`, génération croissante).
   * Les mutations sont appliquées l'une après l'autre dans l'ordre d'appel.
   */
  mutate(fn) {
    try {
      this.#assertMutable();
    } catch (e) {
      return Promise.reject(e);
    }
    return this.#serializeMutation(() => this.#applyMutation(fn));
  }

  configureSources(fn) {
    return this.#serializeMutation(() => {
      if (this.#status === 'waitingTimox')
        throw busy('Publication TimoxVasio en cours ; modification des sources refusée.');
      if (!['stopped', 'failed'].includes(this.#status)) return this.#applyMutation(fn);
      // The audio graph is restored from the latest saved session once the driver is ready.
      const { session, unchanged } = fn(structuredClone(this.#session), { meterIdFor: () => 0 });
      if (unchanged || isDeepStrictEqual(session, this.#session)) return structuredClone(this.#session);
      assertSessionFitsSizing(session, this.#sizing);
      this.#store.save(session);
      this.#commitSession(session);
      this.#rebuildMeterIds();
      return structuredClone(session);
    });
  }

  #serializeMutation(fn) {
    return this.#transaction.serialize(fn);
  }

  audition(id, command, content) {
    return this.#serializeMutation(async () => {
      this.#assertMutable();
      const ctx = this.#ctx,
        active = ctx.audition;
      if (command.action === 'start') {
        if (active) throw busy('Une écoute est déjà active.');
        const plan = auditionPlan(content());
        await ctx.queue.run(startCode(plan, command));
        ctx.audition = { id, client: command.client, plan, key: Boolean(command.key) };
        return;
      }
      if (!active && command.action === 'stop') return;
      if (active?.id !== id || active.client !== command.client) throw busy('Écoute indisponible.');
      if (command.action === 'stop') return this.#stopAudition(ctx);
      if (!active.key) throw busy('Aucun fichier sidechain.');
      await ctx.queue.run('~mxAuditionKey.(' + Number(command.connected) + ')');
    });
  }

  async #stopAudition(ctx, message = '') {
    const { id } = ctx.audition;
    try {
      await ctx.queue.run('~mxAuditionStop.()');
    } catch (error) {
      message = error.message;
      throw error;
    } finally {
      ctx.audition = null;
      this.emit('auditionStopped', { id, message });
    }
  }

  releaseAudition({ id, client }) {
    this.#serializeMutation(async () => {
      const ctx = this.#ctx,
        active = ctx?.audition;
      if (active && (id === active.id || client === active.client)) await this.#stopAudition(ctx);
    }).catch((error) => console.error(error));
  }

  updateAudition({ id, content }) {
    this.#serializeMutation(async () => {
      const ctx = this.#ctx,
        active = ctx?.audition;
      if (active?.id !== id) return;
      try {
        const next = auditionPlan(content);
        const code = changeCode(active.plan, next);
        if (code) await ctx.queue.run(code);
        active.plan = next;
      } catch (error) {
        await this.#stopAudition(ctx, error.message);
      }
    }).catch((error) => console.error(error));
  }

  async validateProcessingVariant(variant) {
    const expression = buildVariant(variant, 2);
    this.#assertMutable();
    const ctx = this.#ctx;
    await ctx.queue.run(`(${expression}).asBytes`);
    if (this.#ctx !== ctx) throw this.#notRunning('arrêt pendant la compilation');
  }

  vstAvailable() {
    return this.#vst.available();
  }
  vstInserts(sourceId) {
    return this.#vst.inserts(sourceId);
  }
  openVst(sourceId, instanceId, pluginPath, beforeStep, firstChannel) {
    return this.#vst.open(sourceId, instanceId, pluginPath, beforeStep, firstChannel);
  }
  presetSession() {
    return this.#vst.presetSession();
  }
  vstControls(source, instance, generation, index, value) {
    return this.#vst.controls(source, instance, generation, index, value);
  }
  vstEditor(source, instance, generation, visible) {
    return this.#vst.editor(source, instance, generation, visible);
  }
  removeVst(sourceId, instanceId) {
    return this.#vst.remove(sourceId, instanceId);
  }

  setPanic(enabled) {
    return this.#serializeMutation(async () => {
      this.#assertMutable();
      const ctx = this.#ctx;
      if (this.masterRenderLane && !enabled)
        throw new ApiError('RECORDING_STATE', 409, 'Sorties coupées pendant le rendu.');
      // Mémoriser PANIC avant l’attente pour ne pas rétablir les sorties si le rendu finit entre-temps.
      if (this.masterRenderLane && enabled) ctx.panic = true;
      await ctx.queue.run(
        this.masterRenderLane
          ? '~mxServer.mute; ~mxSync.(~mxServer)'
          : `~mxOutputGroup.run(${!enabled}); ${enabled ? '' : '~mxServer.unmute; '}~mxSync.(~mxServer)`,
      );
      if (this.#ctx !== ctx) throw this.#notRunning('arrêt pendant la coupure des sorties');
      ctx.panic = enabled;
      if (enabled && ctx.beat) {
        await ctx.queue.run('~mxBeatStop.()');
        this.#beatOff(ctx);
      }
      this.emit('state', this.state());
    });
  }

  /** Relance une source fichier depuis le début, sans modifier la session. */
  restartSourceFile(sourceId) {
    return this.#serializeMutation(async () => {
      const source = this.#session.sources.find((s) => s.id === sourceId);
      if (!source) throw new ApiError('NOT_FOUND', 404, `Source inconnue : ${sourceId}.`);
      if (!source.file) throw new ApiError('VALIDATION', 400, 'Cette source ne lit pas de fichier.');
      this.#assertMutable();
      const ctx = this.#ctx;
      await ctx.queue.run(sourceFileRestartCode(source));
      if (this.#ctx !== ctx) throw this.#notRunning('arrêt pendant la commande');
    });
  }

  /** Relance un lecteur de fichier depuis le début, sans modifier la session. */
  restartLaneFile(laneId, stepId) {
    return this.#serializeMutation(async () => {
      const lane = this.#session.lanes.find((l) => l.id === laneId);
      if (!lane) throw new ApiError('NOT_FOUND', 404, `Couloir inconnu : ${laneId}.`);
      const step = lane.steps.find((s) => s.id === stepId);
      if (step?.stage !== 'laneFile')
        throw new ApiError('NOT_FOUND', 404, 'Lecteur de fichier inconnu dans ce couloir.');
      if (step.bypass || !step.settings.path)
        throw new ApiError('VALIDATION', 400, 'Choisir un fichier et réactiver le lecteur avant de revenir au début.');
      this.#assertMutable();
      const ctx = this.#ctx;
      await ctx.queue.run(laneFileRestartCode(this.#session, lane, step));
      if (this.#ctx !== ctx) throw this.#notRunning('arrêt pendant la commande');
    });
  }

  /** État de l'enregistreur d'une étape : en cours (fichier, début) ou arrêté (dernier fichier écrit). */
  laneRecording(stepId) {
    if (this.#offline?.stepId === stepId) return { ...this.#offline.state };
    const active = this.#laneRecordings.get(stepId);
    if (active) {
      const { file, sampleFormat, sampleRate, startedAt } = active;
      return { state: 'recording', file, sampleFormat, sampleRate, startedAt };
    }
    const stopReason = this.#laneRecordStops.get(stepId);
    const error = this.#renderErrors.get(stepId);
    return {
      state: 'stopped',
      ...(error && { error }),
      file: this.#laneRecordFiles.get(stepId) ?? null,
      ...(stopReason && { stopReason }),
    };
  }

  /**
   * Contrôle périodique (une fois par seconde) des enregistreurs de couloir : un fichier WAV qui approche 4 Gio
   * de données, ou un disque presque plein, arrête l'enregistrement avant que le fichier devienne illisible.
   */
  async tickLaneRecordings(now = performance.now()) {
    for (const recording of [...this.#laneRecordings.values()]) {
      const seconds = (now - recording.startMs) / 1000;
      const bytes = seconds * recording.sampleRate * recording.channels * SAMPLE_FORMAT_BYTES[recording.sampleFormat];
      let reason = null;
      if (bytes >= RECORDING_MAX_DATA_BYTES) reason = 'sizeLimit';
      else {
        try {
          const disk = fs.statfsSync(path.dirname(recording.file));
          if (disk.bavail * disk.bsize < RECORDING_MIN_FREE_BYTES) reason = 'diskFull';
        } catch {
          // Dossier illisible : l'écriture elle-même échouera ; rien à décider ici.
        }
      }
      if (!reason) continue;
      try {
        await this.stopLaneRecording(recording.laneId, recording.stepId, reason);
      } catch (error) {
        this.#journalAppend('service', `arrêt de l'enregistreur de couloir (${reason}) : ${error.message}`);
      }
    }
  }

  /** Démarre l'enregistreur d'une étape dans un nouveau fichier WAV, sans modifier la session. */
  #renderFile(lane, step, file, render) {
    if (this.#ctx?.beat) throw busy('Arrêtez la détection de tempo avant le rendu hors ligne.');
    if (this.#offline) throw new ApiError('RECORDING_STATE', 409, 'Un rendu hors ligne est déjà en cours.');
    const input = render
      ? { root: lane, owner: lane.sourceId, path: render.path, width: 2 }
      : laneRenderInput(this.#session, lane, step.id);
    if (!input)
      throw new ApiError(
        'VALIDATION',
        400,
        'Utilisez une source fichier ou un seul lecteur actif avec un fichier avant l’enregistreur.',
      );
    const { root, owner, readerId } = input;
    const sampleRate = this.#audioClock.sampleRate;
    const { sampleFormat } = step.settings;
    const controller = new AbortController();
    const options = this.#serverOptions();
    const ctx = this.#ctx;
    const job = {
      controller,
      master: !!render,
      laneId: lane.id,
      stepId: step.id,
      rootId: root.id,
      state: { state: 'recording', offline: true, file, sampleFormat, sampleRate, startedAt: new Date().toISOString() },
    };
    this.#offline = job;
    if (render) {
      this.#laneRecordFiles.delete(step.id);
      this.emit('state', this.state());
    }
    const quote = (s) => JSON.stringify(s.replaceAll('\\', '/'));
    const script = quote(path.join(SC_DIR, 'lane-render.scd'));
    const prepare = async (score) => {
      // Volume est placé après le groupe par défaut, donc après les DiskOut des couloirs et du Master.
      if (render) await ctx.queue.run('~mxServer.mute; ~mxSync.(~mxServer)');
      controller.signal.throwIfAborted();
      return this.diagnostic(
        script +
          '.load.value(' +
          [
            JSON.stringify(owner),
            JSON.stringify(step.id),
            quote(score),
            JSON.stringify(root.kind),
            readerId ? JSON.stringify(readerId) : 'nil',
            ...(render ? [quote(render.path)] : []),
          ].join(',') +
          ')',
      );
    };
    job.done = renderLane({
      onProgress: render
        ? (progress) => {
            job.progress = progress;
            this.emit('state', this.state());
          }
        : undefined,
      input: input.path,
      interpolation: render?.interpolation,
      vstExtension: this.#ctx?.vstExtension,
      prepare,
      file,
      signal: controller.signal,
      channels: input.width,
      sampleRate,
      sampleFormat,
      options,
      executable: process.platform === 'win32' ? path.join(this.#scDir, 'scsynth.exe') : 'scsynth',
    })
      .then(() => {
        this.#laneRecordFiles.set(step.id, file);
        this.#journalAppend('service', 'Rendu terminé : ' + file);
      })
      .catch((error) => {
        if (!controller.signal.aborted) {
          this.#renderErrors.set(step.id, error.message);
          this.#journalAppend('service', 'Échec du rendu : ' + error.message);
        }
      })
      .finally(async () => {
        if (render && this.#ctx === ctx && !ctx.panic) {
          try {
            await ctx.queue.run('~mxServer.unmute; ~mxSync.(~mxServer)');
          } catch (error) {
            ctx.panic = true;
            this.#journalAppend('service', 'Rétablissement des sorties impossible : ' + error.message);
          }
        }
        this.#offline = null;
        if (render) this.emit('state', this.state());
        this.#laneRecordingChanged(lane.id, step.id);
      });
    return this.#laneRecordingChanged(lane.id, step.id);
  }

  startLaneRecording(laneId, stepId, offline = false, render) {
    return this.#serializeMutation(async () => {
      const { lane, step } = this.#laneRecorder(laneId, stepId, render);
      if (step.bypass)
        throw new ApiError('VALIDATION', 400, 'Réactiver l’enregistreur avant de lancer l’enregistrement.');
      if (this.#laneRecordings.has(stepId) || this.#offline?.stepId === stepId)
        throw new ApiError('RECORDING_STATE', 409, 'Cet enregistreur est déjà en cours.');
      if (render && this.#session.sources.find((s) => s.id === lane.sourceId)?.file?.path !== render.path)
        throw new ApiError('VALIDATION', 400, 'Choisissez une source fichier et vérifiez le chemin de son fichier.');
      if (!render && !this.#recordingsDir)
        throw new ApiError('RECORDING_OPEN_FAILED', 502, 'Aucun dossier d’enregistrement configuré.');
      this.#assertMutable();
      if (!render) fs.mkdirSync(this.#recordingsDir, { recursive: true });
      const label = rootLane(this.#session.lanes, lane)?.name ?? lane.name;
      const file =
        render?.outputPath ??
        path.join(this.#recordingsDir, laneRecordingFileName(new Date(), offline ? 'rendu-' + label : label));
      if (
        fs.existsSync(file) ||
        this.#offline?.state.file === file ||
        [...this.#laneRecordings.values()].some((r) => r.file === file)
      )
        throw new ApiError(
          'RECORDING_FILE_EXISTS',
          409,
          render
            ? `Choisissez un autre nom, le fichier existe déjà : ${file}`
            : `Le fichier existe déjà : ${file}. Réessayer dans une seconde.`,
        );
      this.#renderErrors.delete(stepId);
      if (offline) {
        this.#laneRecordStops.delete(stepId);
        return this.#renderFile(lane, step, file, render);
      }
      const { sampleFormat } = step.settings;
      const ctx = this.#ctx;
      const reply = String(
        await ctx.queue.run(laneRecordStartCode(this.#session, lane, step, file, sampleFormat), { result: true }),
      );
      if (this.#ctx !== ctx) throw this.#notRunning('arrêt pendant la commande');
      const m = /^recording\|(\d+)$/.exec(reply);
      if (!m) throw new ApiError('SC_COMMAND_FAILED', 502, `Réponse inattendue de sclang (enregistreur) : ${reply}`);
      const root = rootLane(this.#session.lanes, lane);
      const channels =
        root?.kind === 'source'
          ? (this.#session.sources.find((x) => x.id === root.sourceId)?.width ?? 2)
          : (root?.width ?? 2);
      this.#laneRecordStops.delete(stepId);
      this.#laneRecordings.set(stepId, {
        channels,
        startMs: performance.now(),
        seq: ++this.#laneRecordSeq,
        laneId,
        stepId,
        rootId: root?.id,
        file,
        sampleFormat,
        sampleRate: Number(m[1]),
        startedAt: new Date().toISOString(),
      });
      this.#laneRecordFiles.set(stepId, file);
      this.#journalAppend('service', `enregistrement de couloir : ${file}`);
      if (!this.#laneRecordTimer) {
        this.#laneRecordTimer = setInterval(() => this.tickLaneRecordings().catch(() => {}), 1000);
        this.#laneRecordTimer.unref?.();
      }
      return this.#laneRecordingChanged(laneId, stepId);
    });
  }

  /** Arrête l'enregistreur d'une étape : le fichier est fermé et son en-tête finalisé. */
  stopLaneRecording(laneId, stepId, reason = null) {
    return this.#serializeMutation(async () => {
      const { lane, step } = this.#laneRecorder(laneId, stepId);
      if (this.#offline?.stepId === stepId) {
        this.#offline.controller.abort();
        await this.#offline.done;
        return this.laneRecording(stepId);
      }
      if (!this.#laneRecordings.has(stepId))
        throw new ApiError('RECORDING_STATE', 409, 'Aucun enregistrement en cours sur cet enregistreur.');
      this.#assertMutable();
      const ctx = this.#ctx;
      const reply = String(await ctx.queue.run(laneRecordStopCode(this.#session, lane, step), { result: true }));
      if (this.#ctx !== ctx) throw this.#notRunning('arrêt pendant la commande');
      if (reply !== 'stopped')
        throw new ApiError('SC_COMMAND_FAILED', 502, `Réponse inattendue de sclang (enregistreur) : ${reply}`);
      this.#laneRecordings.delete(stepId);
      if (reason) this.#laneRecordStops.set(stepId, reason);
      this.#stopLaneRecordTimer();
      return this.#laneRecordingChanged(laneId, stepId);
    });
  }

  #stopLaneRecordTimer() {
    if (this.#laneRecordings.size || !this.#laneRecordTimer) return;
    clearInterval(this.#laneRecordTimer);
    this.#laneRecordTimer = null;
  }

  #laneRecorder(laneId, stepId, render) {
    const lane = this.#session.lanes.find((l) => l.id === laneId);
    if (!lane) throw new ApiError('NOT_FOUND', 404, `Couloir inconnu : ${laneId}.`);
    if (
      stepId === 'master-render-' + laneId &&
      lane.kind === 'source' &&
      (render || this.#offline?.stepId === stepId)
    ) {
      return { lane, step: { id: stepId, settings: render } };
    }
    const step = lane.steps.find((s) => s.id === stepId);
    if (step?.stage !== 'laneRecord')
      throw new ApiError('NOT_FOUND', 404, 'Enregistreur de fichier inconnu dans ce couloir.');
    return { lane, step };
  }

  #laneRecordingChanged(laneId, stepId) {
    const state = this.laneRecording(stepId);
    this.emit('laneRecording', { laneId, stepId, ...state });
    if (this.masterRenderLane && stepId !== this.#offline.stepId) this.emit('state', this.state());
    return state;
  }

  /**
   * Un enregistrement s'arrête à coup sûr quand son étape est retirée ou contournée, ou change de programme de
   * couloir. Les autres cas (source reconstruite par un recâblage ou un préréglage) sont relus dans scsynth.
   */
  #laneRecordingSurvives(recording, session) {
    if (recording.stepId === 'master-render-' + recording.laneId)
      return session.lanes.some((l) => l.id === recording.laneId);
    const lane = session.lanes.find((l) => l.steps.some((s) => s.id === recording.stepId));
    const step = lane?.steps.find((s) => s.id === recording.stepId);
    if (!step || step.bypass) return false;
    return rootLane(session.lanes, lane)?.id === recording.rootId;
  }

  /**
   * Relit dans scsynth les enregistreurs dont le fichier est ouvert, après la commande de session qui vient de
   * passer dans la file : un enregistrement absent (source reconstruite) est annoncé arrêté. Un enregistrement
   * démarré après l'envoi de la lecture n'est pas concerné.
   */
  #confirmLaneRecordings() {
    const ctx = this.#ctx;
    if (!ctx?.queue) return;
    const seq = this.#laneRecordSeq;
    ctx.queue
      .run('~mxLaneRecordActive.()', { result: true })
      .then((reply) => {
        if (this.#ctx !== ctx) return;
        const [head, ...active] = String(reply).split('|');
        if (head !== 'active') throw Error(`Réponse inattendue de sclang (enregistreurs) : ${reply}`);
        this.#endLaneRecordings((recording) => recording.seq <= seq && !active.includes(recording.stepId));
      })
      .catch((error) => this.#journalAppend('service', `état des enregistreurs de couloir : ${error.message}`));
  }

  /** Oublie les enregistrements retenus par `ends` (tous sans filtre) et annonce leur arrêt. */
  #endLaneRecordings(ends) {
    if (!ends) this.#offline?.controller.abort();
    for (const recording of [...this.#laneRecordings.values()]) {
      if (ends && !ends(recording)) continue;
      this.#laneRecordings.delete(recording.stepId);
      this.#stopLaneRecordTimer();
      const lane = this.#session?.lanes.find((l) => l.steps.some((s) => s.id === recording.stepId));
      this.#laneRecordingChanged(lane?.id ?? recording.laneId, recording.stepId);
    }
  }

  setSourceViz(id, enabled) {
    return this.#serializeMutation(async () => {
      const source = this.#session.sources.find((item) => item.id === id);
      if (!source) throw new ApiError('NOT_FOUND', 404, `Source inconnue : ${id}.`);
      if ((this.vizIndex(id) !== null) === enabled) return structuredClone(source);
      this.#assertMutable();
      const ctx = this.#ctx;
      await ctx.queue.run(setSourceVizCode(id, enabled));
      if (this.#ctx !== ctx) throw this.#notRunning('arrêt pendant la commande');
      if (enabled) {
        ctx.viz ??= new Map();
        const used = new Set(ctx.viz.values());
        let next = ctx.nextVizIndex ?? 0;
        while (used.has(next)) next = (next + 1) & VIZ_MAX_INDEX;
        ctx.viz.set(id, next);
        ctx.nextVizIndex = (next + 1) & VIZ_MAX_INDEX;
      } else {
        ctx.viz.delete(id);
      }
      this.emit('vizState');
      return structuredClone(source);
    });
  }

  #beatOff(ctx, reason) {
    if (ctx.beat) ctx.tempoLog((reason || 'arrêt') + ' · ' + ctx.beat.point);
    ctx.beatTrace = null;
    ctx.beat = null;
    ctx.beatLast = null;
    this.emit('meter', { type: 'laneBeat', data: reason ? { mode: 'off', error: reason } : { mode: 'off' } });
    return { mode: 'off' };
  }

  beatPorts() {
    return this.#serializeMutation(async () => {
      this.#assertMutable();
      const names = await this.#ctx.queue.run('~mxBeatPorts.()', { result: true });
      return { ports: names ? String(names).split('\n') : [] };
    });
  }

  setBeat(config) {
    return this.#serializeMutation(async () => {
      this.#assertMutable();
      const ctx = this.#ctx;
      if (config.mode === 'off') {
        await ctx.queue.run('~mxBeatStop.()');
        return this.#beatOff(ctx);
      }
      const cueArgs = [!!config.cue, config.cue?.level ?? -24, config.cue?.meter ?? 4, config.cue?.accent ?? 0].join(
        ',',
      );
      if (config.mode === 'click') {
        const active = ctx.beat;
        if (!active || active.mode === 'metronome') throw busy('Démarrez une horloge audio ou Link.');
        const result = await ctx.queue.run('~mxBeatCue.(' + cueArgs + ')', { result: true });
        if (result !== 'ok' || ctx.beat !== active) throw busy('Horloge arrêtée.');
        ctx.beat = { ...active };
        if (config.cue) ctx.beat.cue = config.cue;
        else delete ctx.beat.cue;
        return ctx.beat;
      }
      if (config.mode === 'grid') {
        if (!ctx.beat || !['publish', 'audio'].includes(ctx.beat.mode))
          throw busy('Démarrez une détection audio avant de confirmer la grille.');
        const { a, b, count } = config;
        const result = await ctx.queue.run(
          '~mxBeatConfirm.(' + [a, b, count, config.bpm ?? 0, config.offset ?? 0, !!config.keepPhase].join(',') + ')',
          { result: true },
        );
        if (result !== 'ok') throw new ApiError('VALIDATION', 400, String(result));
        return ctx.beat;
      }
      if (this.#offline || ctx.panic || ctx.beat)
        throw busy('Arrêtez le rendu, PANIC ou l’horloge active avant de démarrer.');
      const problem = spectrumPointProblem(this.#session.lanes, config.point, this.#session.sources);
      if (problem) throw new ApiError('VALIDATION', 400, problem);
      const [entry] = laneProbeEntries(this.#session, [config.point]);
      const standalone = config.mode === 'metronome';
      const port = standalone ? -1 : config.port;
      const mode = { metronome: 'audio', audio: 'audio', publish: 'publish', follow: 'follow' }[config.mode];
      if (!entry || !mode || !Number.isInteger(port))
        throw new ApiError('VALIDATION', 400, 'Configuration du tempo invalide.');
      ctx.beatStarting = config;
      const reply = await ctx.queue.run(
        `~mxBeatStart.(${entry},\\${mode},${port},${config.loss === 'hold'},${config.review === true},${config.midiMs ?? 0},${config.linkMs ?? 0},${cueArgs},${config.lowHz ?? 0},${standalone ? config.bpm : 0})`,
        {
          result: true,
        },
      );
      const started = ctx.beatStarting === config && ctx.beatLast?.point === config.point ? ctx.beatLast : null;
      if (ctx.beatStarting === config) ctx.beatStarting = null;
      if (this.#ctx !== ctx) throw this.#notRunning('arrêt pendant la commande');
      if (reply !== 'ok') {
        ctx.beatLast = null;
        throw new ApiError('SC_COMMAND_FAILED', 502, String(reply));
      }
      ctx.beat = config;
      // L'état reçu pendant le démarrage (tempo, pairs) complète la configuration annoncée.
      ctx.beatLast = started ? { ...started, ...config } : config;
      this.emit('meter', { type: 'laneBeat', data: ctx.beatLast });
      // Premier état reçu pendant le démarrage : la mesure est déjà arrivée.
      const trace = (ctx.beatTrace = { attacks: 0, received: !!started });
      ctx.tempoLog(
        [
          config.point,
          config.mode,
          port < 0 ? 'sans MIDI' : 'port MIDI ' + port,
          config.lowHz ? 'passe-bas ' + config.lowHz + ' Hz' : null,
          config.review ? 'confirmation A/B' : null,
          config.cue ? 'clic Cue' : null,
        ]
          .filter(Boolean)
          .join(' · '),
      );
      if (started) ctx.tempoLog('Première mesure reçue · ' + config.point);
      setTimeout(() => {
        if (this.#ctx === ctx && ctx.beatTrace === trace && !trace.received)
          ctx.tempoLog('Aucune mesure reçue de SuperCollider après 2 s · ' + config.point);
      }, 2000).unref();
      return config;
    }).catch((error) => {
      if (this.#ctx?.beatStarting === config) this.#ctx.beatStarting = null;
      this.#ctx?.tempoLog?.('Échec ' + config.mode + ' · ' + error.message);
      throw error;
    });
  }

  /**
   * Détail de la détection de tempo (attaques, crêtes, temps, phase, dérive), envoyé par SuperCollider
   * seulement tant qu'un destinataire le demande. Sans demande, seuls les changements d'état arrivent.
   */
  setBeatWatch(watch, client = '') {
    return this.#serializeMutation(async () => {
      const ctx = this.#status === 'running' ? this.#ctx : null;
      if (!ctx) return { watch: false };
      // Un destinataire par client : le détail s'arrête quand le dernier le rend ou se déconnecte.
      ctx.beatWatchers ??= new Set();
      const before = ctx.beatWatchers.size > 0;
      if (watch) ctx.beatWatchers.add(client);
      else ctx.beatWatchers.delete(client);
      const after = ctx.beatWatchers.size > 0;
      if (before !== after) {
        // Échec, refus ou délai dépassé : l'appartenance revient à l'état d'avant, la demande reste à refaire.
        const restore = () => {
          if (watch) ctx.beatWatchers.delete(client);
          else ctx.beatWatchers.add(client);
        };
        let reply;
        try {
          reply = await ctx.queue.run('~mxBeatWatch.(' + after + ')', { result: true });
        } catch (error) {
          restore();
          throw error;
        }
        if (this.#ctx !== ctx) throw this.#notRunning('arrêt pendant la commande');
        if (reply !== 'ok') {
          restore();
          throw new ApiError('SC_COMMAND_FAILED', 502, String(reply));
        }
      }
      return { watch: ctx.beatWatchers.has(client) };
    });
  }

  /** Client déconnecté : ses demandes de détail du tempo tombent avec lui. */
  releaseBeatWatch(client) {
    const ctx = this.#ctx;
    if (!ctx?.beatWatchers?.delete(client) || ctx.beatWatchers.size) return;
    // Le client est parti : il ne reste pas inscrit, même si l'arrêt du détail échoue ; l'échec est journalisé.
    return this.#serializeMutation(async () => {
      if (this.#ctx !== ctx || ctx.beatWatchers.size) return;
      const reply = await ctx.queue.run('~mxBeatWatch.(false)', { result: true });
      if (reply !== 'ok') throw new Error(String(reply));
    }).catch((error) => ctx.tempoLog?.('Arrêt du détail du tempo refusé après déconnexion · ' + error.message));
  }

  /** Dernier état du tempo, rejoué à la connexion d'un client (null sans horloge). */
  beatState() {
    const ctx = this.#status === 'running' ? this.#ctx : null;
    return ctx?.beat ? (ctx.beatLast ?? ctx.beat) : null;
  }

  /** Points mesurés par le Spectre (« couloir » ou « couloir@étape ») ; vide tant que le moteur ne tourne pas. */
  laneSpectrumState() {
    const ctx = this.#status === 'running' ? this.#ctx : null;
    return {
      points: [...(ctx?.laneSpectrum ?? [])],
      unplaced: [...(ctx?.laneSpectrumUnplaced ?? [])],
      bandsHz: [...LANE_SPECTRUM_BANDS_HZ],
      rateHz: LANE_SPECTRUM_RATE_HZ,
    };
  }

  /** Remplace l'ensemble des points mesurés. Un ensemble vide arrête toute analyse. */
  setLaneSpectrum(points) {
    return this.#serializeMutation(async () => {
      for (const point of points) {
        const problem = spectrumPointProblem(this.#session.lanes, point, this.#session.sources);
        if (!problem) continue;
        const unknown = problem.startsWith('Couloir inconnu');
        throw new ApiError(unknown ? 'NOT_FOUND' : 'VALIDATION', unknown ? 404 : 400, problem);
      }
      const wanted = new Set(points);
      const ctx = this.#ctx;
      const active = this.#status === 'running' ? ctx?.laneSpectrum : undefined;
      if (!wanted.size && !active?.size) return this.laneSpectrumState();
      this.#assertMutable();
      const reply = await ctx.queue.run(laneSpectrumCode(this.#session, wanted), { result: true });
      if (this.#ctx !== ctx) throw this.#notRunning('arrêt pendant la commande');
      if (!this.#acceptLaneSpectrum(ctx, wanted, reply))
        throw new ApiError('SC_COMMAND_FAILED', 502, `Analyse des couloirs refusée : ${String(reply).slice(7)}`);
      return this.laneSpectrumState();
    });
  }

  #publishLaneSpectrumPlacement(ctx, error) {
    ctx.relay?.retainPoints(ctx.laneSpectrum);
    this.emit('meter', {
      type: 'laneSpectrumPlacement',
      data: {
        unplaced: [...ctx.laneSpectrumUnplaced],
        bandsHz: [...LANE_SPECTRUM_BANDS_HZ],
        ...(error === undefined ? {} : { error }),
      },
    });
  }

  /** Retient la réponse de ~mxLaneSpectrumSet ; faux si sclang a tout retiré après un échec. */
  #acceptLaneSpectrum(ctx, wanted, reply, refresh = false) {
    const text = String(reply ?? '');
    if (text.startsWith('failed|')) {
      const error = text.slice(7);
      ctx.laneSpectrum = new Set();
      ctx.laneSpectrumUnplaced = [];
      this.#publishLaneSpectrumPlacement(ctx, error);
      this.#journalAppend('service', `analyse des couloirs arrêtée : ${error}`);
      return false;
    }
    ctx.laneSpectrum = wanted;
    const unplaced = text.startsWith('ok|') && text.length > 3 ? text.slice(3).split(',') : [];
    // Le refresh est un événement : conserver seulement les points encore demandés.
    ctx.laneSpectrumUnplaced = refresh ? unplaced.filter((point) => wanted.has(point)) : unplaced;
    this.#publishLaneSpectrumPlacement(ctx);
    return true;
  }

  #assertMutable() {
    if (this.#status === 'running') return;
    if (this.#status === 'stopped' || this.#status === 'failed') {
      throw new ApiError('ENGINE_NOT_RUNNING', 409, "Le moteur n'est pas démarré.");
    }
    throw busy("Le moteur change d'état ; mutation refusée pour l'instant.");
  }

  #applyMutation(fn) {
    if (this.masterRenderLane)
      throw new ApiError('RECORDING_STATE', 409, 'Réglages verrouillés pendant le rendu Master.');
    return this.#transaction.apply(fn);
  }

  /** Lit le graphe scsynth dans le même ordre de sérialisation que les mutations. */
  processingSnapshot({ sourceId, includeOutputs = false, overview = false } = {}) {
    return this.#serializeMutation(async () => {
      const session = this.session();
      const ctx = this.#ctx;
      const ids = session.sources.filter(({ id }) => overview || id === sourceId).map(({ id }) => id);
      const definitions = new Map();
      if (this.#status === 'running' && (ids.length > 0 || includeOutputs)) {
        try {
          const result = await ctx.queue.run(processingModelsCode(ids, includeOutputs), { result: true });
          if (ctx !== this.#ctx || this.#status !== 'running')
            throw new ApiError('ENGINE_NOT_RUNNING', 409, 'Le moteur a changé pendant la lecture du graphe.');
          for (const [id, stage, def] of JSON.parse(result)) definitions.set(`${id}:${stage}`, def);
        } catch (error) {
          this.#journalAppend('service', `Lecture des modèles chargés : ${error.message}`);
          if (error instanceof ApiError) throw error;
          throw new ApiError('SC_COMMAND_FAILED', 502, `Lecture des modèles chargés : ${error.message}`);
        }
      }
      return { session, status: this.#status, definitions };
    });
  }

  measureResponse(target, output, points, overrides = null) {
    return this.#measurements.response(target, output, points, overrides);
  }
  signalTopology() {
    return this.#measurements.topology();
  }
  moveTopology(operation, request) {
    return this.#measurements.move(operation, request);
  }
  stageSpectrum(request) {
    return this.#measurements.spectrum(request);
  }
  signalGraph() {
    return this.#measurements.graph();
  }

  /** Commande de mesure (bancs) : ne modifie pas la session ; sérialisée avec les autres commandes sclang. */
  async diagnostic(code) {
    if (this.#status !== 'running') throw new ApiError('ENGINE_NOT_RUNNING', 409, "Le moteur n'est pas démarré.");
    return this.#ctx.queue.run(code, { result: true });
  }

  /** Arbre des nœuds du serveur (/g_queryTree) ; avec `controls`, valeurs des contrôles de chaque Synth. */
  async nodeTree({ controls = false } = {}) {
    if (this.#status !== 'running') throw new ApiError('ENGINE_NOT_RUNNING', 409, "Le moteur n'est pas démarré.");
    const payload = await this.#ctx.queue.run(nodeTreeCode(controls ? 1 : 0), { result: true });
    return decodeServerTree(JSON.parse(payload));
  }
}
