import { createHash } from 'node:crypto';
import { isDeepStrictEqual } from 'node:util';
import { describeSources, inputChannels, sameInputRouting } from '../session/source-inputs.js';
import { processingActive, projectTopology } from '../contract/signal-topology.js';
import { createImpulseRenderer } from './impulse-render.js';
import { responseSettings, measuredResponse, previewCode } from './measured-response.js';
import { beginStageSpectrum } from './stage-spectrum.js';
import { readTopologyPorts } from './topology-ports.js';
import { topologyMove } from './topology-move.js';
import { rootLane } from '../contract/lanes.js';
import { laneSplitterCode } from '../sc/lane-splitters.js';
import { materialize } from '../session/session-lanes.js';
import { spawn } from 'node:child_process';
import { EventEmitter } from 'node:events';
import dgram from 'node:dgram';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { STAGE_LABELS } from '../contract/descriptors.js';
import { ApiError } from '../contract/errors.js';
import {
  applySessionCode,
  laneVstOrderCode,
  outputLaneCode,
  sourceLaneCode,
  laneSendCode,
  processingModelsCode,
  restoreSessionCode,
  setSourceVizCode,
  laneSpectrumCode,
} from '../sc/commands.js';
import { VIZ_MAX_INDEX } from '../contract/viz.js';
import { LANE_SPECTRUM_BANDS_HZ, LANE_SPECTRUM_RATE_HZ } from '../contract/analyzer.js';
import { VstCatalog } from './vst-catalog.js';
import { VstInserts } from './vst-inserts.js';
import { CommandQueue } from './command-queue.js';
import { buildVariant, variantSessionCode } from '../sc/variant-code.js';
import { MeterRelay } from './meter-relay.js';
import { Analyzer } from './analyzer.js';
import { OscListener } from './osc-listener.js';
import { resolveVstExtension } from './vst-extension.js';
import { Recorder } from './recorder.js';
import { ProcessRegistry, resolveScsynthWindows } from './process-registry.js';
import { EngineJournal, JOURNAL_CAPACITY } from './engine-journal.js';
import { ProcessSupervisor } from './process-supervisor.js';
import {
  DEFAULT_SIZING,
  SYNTHDEF_TIMEOUT_SECONDS,
  assertSessionFitsSizing,
  computeServerOptions,
} from './server-options.js';
import { DEFAULT_TIMOXVASIO_ENGINE_EXE, DEFAULT_TIMOXVASIO_URL, TimoxVasioClient } from './timoxvasio-client.js';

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
// Une chaîne VST3 par couloir ; `lane` est le couloir qui porte le programme (celui du répartiteur pour une bande).
function vstChains(session) {
  return session.lanes.map((lane) => ({
    lane: rootLane(session.lanes, lane),
    steps: lane.steps,
    sourceId: lane.kind === 'band' ? lane.id : (lane.sourceId ?? lane.outputId ?? lane.id),
    writer: lane.kind === 'source' ? 'mix' : 'writer',
  }));
}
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

const SIGNAL_STAGE_KINDS = new Map(
  Object.entries({ input: 'input', writer: 'output', vst: 'vst', vstReturn: 'selector' }),
);

const SIGNAL_STAGE_LABELS = {
  ...STAGE_LABELS.source,
  ...STAGE_LABELS.output,
  input: 'Entrée matérielle',
  inputGain: 'Gain et mesure d’entrée',
  dyn: STAGE_LABELS.source.bandCompressor,
  mix: 'Mix vers Master et Cue',
  base: 'Traitements de sortie',
  writer: 'Sortie matérielle',
  vst: 'Plugin VST3',
  vstReturn: 'Direct / effet',
  laneSplit: 'Répartiteur LR4',
  lanePhase: 'Alignement de phase LR4',
  laneSum: 'Somme des bandes',
};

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
  #vstSupervisorFactory;
  #vstExtensionResolver;
  #store;
  #processes;
  #langFactory;
  #listenerFactory;
  #resolveScsynth;
  #watchMs;
  #timoxVasio;
  #tvInfo = null;
  #audioClock = null;
  #scDir;
  #langPort;
  #journal;
  #askTimeoutMs;
  #resolveAttempts;
  #sizing;
  #status = 'stopped';
  #error = null;
  #scsynthPid = null;
  #models = { Compander: true, CompanderD: false, FaustRMS: false };
  #session;
  #generation = 0;
  #renderImpulse;
  #responseSequence = 0;
  #responseCache = new Map();
  #responseRevisions = new Map();
  #meterIds = new Map();
  #nextMeterId = 0;
  #ctx = null;
  #abortBoot = null;
  #cleanup = Promise.resolve();
  #transition = false;
  #mutations = Promise.resolve();
  #runtime = null;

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
    resolveAttempts = 20,
    apiUrl = process.env.SCMIXER_TIMOXVASIO_URL || DEFAULT_TIMOXVASIO_URL,
    timoxVasioEngineExe = process.env.SCMIXER_TIMOXVASIO_ENGINE_EXE || DEFAULT_TIMOXVASIO_ENGINE_EXE,
    scDir = DEFAULT_SC_DIR,
    timoxVasio,
    impulseRenderer = createImpulseRenderer(),
    vstDirectory,
    vstProbe,
    vstSupervisorFactory = async (options) => {
      const { VstHostSupervisor } = await import('./vst-host-supervisor.js');
      return new VstHostSupervisor(options);
    },
    vstExtensionResolver = resolveVstExtension,
    sizing = DEFAULT_SIZING,
    recordingsDir = null,
  }) {
    super();
    this.#sizing = Object.freeze({ maxSourceWidth: sizing.maxSourceWidth, maxSources: sizing.maxSources });
    computeServerOptions(this.#sizing); // valide le dimensionnement dès la construction
    this.#verifyPorts = verifyPorts;
    this.vstCatalog = new VstCatalog({
      dataDir,
      defaultDirectories: vstDirectory ? [vstDirectory] : undefined,
      probe: vstProbe,
    });
    this.#vstSupervisorFactory = vstSupervisorFactory;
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
    this.#resolveAttempts = resolveAttempts;
    this.#timoxVasio =
      timoxVasio ??
      new TimoxVasioClient({ apiUrl, registry: this.#processes.registry, engineExe: timoxVasioEngineExe });
    this.#timoxVasio.on?.('routingError', (message) => this.#journalAppend('timoxVasio', message));
    this.#scDir = scDir;
    this.#renderImpulse = impulseRenderer;
    this.#journal = new EngineJournal({
      logFile: dataDir ? path.join(dataDir, 'logs', 'sclang.log') : null,
      onLine: (line) => this.emit('log', line),
    });
    this.#session = store.load();
    if (store.discarded) this.#journalAppend('service', store.discarded);
    /** Enregistrement WAV de la sortie Master ; commandes par la file sclang, sans modifier la session. */
    this.recorder = new Recorder({ run: (code) => this.diagnostic(code), dir: recordingsDir });
    this.analyzer = new Analyzer({ run: (code) => this.diagnostic(code) });
  }

  state() {
    return {
      status: this.#status,
      panic: this.#ctx?.panic === true,
      error: this.#error,
      scsynthPid: this.#scsynthPid,
      expectedInputChannels: expectedInputChannels(this.#session),
      inputLatencyMs: null,
      outputLatencyMs: null,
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
      models: { ...this.#models },
    };
  }

  /** Session courante (copie profonde). */
  session() {
    return structuredClone(this.#session);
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

  async inputDevice() {
    return this.#timoxVasio.inputDevice?.(this.#scsynthPid) ?? this.cachedInputDevice();
  }

  vizIndex(id) {
    return this.#ctx?.viz?.get(id) ?? null;
  }

  async #publishTimoxInputs(session) {
    if (!this.#timoxVasio.publishInputs) return;
    const inputs = expectedInputChannels(session);
    if (inputs.length === 0) {
      await this.#timoxVasio.publishInputs(session, this.#scsynthPid);
      return;
    }
    const channels = inputs.join(', ');
    this.#journalAppend(
      'timoxVasio',
      `attente de l'activation par TimoxVasio des entrées ${channels} de scsynth PID ${this.#scsynthPid}`,
    );
    await this.#timoxVasio.publishInputs(session, this.#scsynthPid);
    this.#tvInfo = { ...this.#tvInfo, state: 'running' };
    this.#journalAppend(
      'timoxVasio',
      `configuration appliquée : entrées ${channels} actives, canaux ASIO et callbacks confirmés`,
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
      for (const job of this.#responseCache.values()) job.controller.abort();
      this.#responseCache.clear();
      this.#renderImpulse.dispose?.().catch(() => {});
    }
    this.#error = error;
    if (status === 'stopped' || status === 'failed') this.#timoxVasio.clearRouting?.();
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
    for (const target of updated) this.#invalidateResponse(target);
    const removed = new Map(previous.lanes.map((lane) => [lane.id, lane.revision]));
    for (const lane of session.lanes) {
      if (removed.get(lane.id) !== lane.revision) {
        const target = lane.sourceId ?? lane.outputId;
        if (target && !updated.includes(target)) this.#invalidateResponse(target);
        this.emit('lanes.changed', { laneId: lane.id, revision: lane.revision });
      }
      removed.delete(lane.id);
    }
    for (const [laneId, revision] of removed) this.emit('lanes.changed', { laneId, revision: revision + 1 });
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
    return computeServerOptions({ ...this.#sizing, sampleRate: this.#audioClock.sampleRate });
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
      __MX_DEVICE__: AUDIO_DEVICE,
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
      // Une session persistée au-delà du dimensionnement ne peut pas être restaurée : refus avant tout démarrage.
      assertSessionFitsSizing(this.#session, this.#sizing);
      await this.#cleanup;
      await this.#processes.recoverOrphans();
      const foreign = await this.#processes.foreignScsynth();
      if (foreign.length > 0) {
        const pids = foreign.map((p) => p.pid).join(', ');
        throw busy(`Un scsynth.exe non inscrit par ce moteur est déjà actif (PID ${pids}) ; démarrage refusé.`);
      }
      // TimoxVasio supervisé puis horloge imposée, lues à chaque démarrage ; aucune surveillance ensuite.
      // L'hôte et son transport ne sont jamais arrêtés par le moteur (voir TimoxVasioClient).
      await this.#verifyPorts([this.#langPort, SERVER_PORT]);
      this.#tvInfo = null;
      const { audioClock: clock, info } = await this.#timoxVasio.prepare();
      this.#tvInfo = info;
      this.#audioClock = { sampleRate: clock.sampleRate, bufferFrames: clock.bufferFrames };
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
    let staleStatuses = 0;
    ctx.listener.on('message', (message) => {
      if (this.#ctx !== ctx) return;
      if (message.address === '/viz') {
        const [id, tap, phase] = message.args;
        const index = this.vizIndex(id);
        if (index !== null) this.emit('viz', { index, tap, phase, args: message.args });
        return;
      }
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
        if (event.type === 'laneSpectrum' && !ctx.laneSpectrum?.has(event.data.laneId)) return;
        this.emit('meter', event);
      }
    });
    const relayPort = await ctx.listener.start();
    await this.#alive(ctx);
    const includePaths = [path.join(SC_DIR, 'plugins')];
    ctx.vstExtension = this.#vstExtensionResolver();
    if (ctx.vstExtension) includePaths.push(ctx.vstExtension);
    const writeLog = this.#journal.openRun();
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
    let lastError;
    for (let attempt = 0; attempt < this.#resolveAttempts; attempt += 1) {
      try {
        found = await this.#resolveScsynth({
          launcherPid,
          sclangPid: sclang.pid,
          serverPort,
          serverExecutable,
          device: AUDIO_DEVICE,
        });
        break;
      } catch (e) {
        lastError = e;
        await this.#alive(ctx);
        await sleep(250);
      }
    }
    await this.#alive(ctx);
    if (!found) {
      throw new Error(
        `scsynth n'a pas pu être identifié (lanceur PID ${launcherPid}, sclang PID ${sclang.pid}) : ${lastError?.message ?? 'inconnu'}. ` +
          "Aucun processus non identifié n'est arrêté ; vérifier manuellement ces PID.",
      );
    }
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
      // A new configuration supersedes the pending driver report, even without audio callbacks.
      for (;;) {
        const session = this.#session;
        const changed = new Promise((resolve) => {
          ctx.inputsChanged = resolve;
        });
        try {
          await Promise.race([this.#publishTimoxInputs(session), changed]);
          await this.#alive(ctx);
        } finally {
          ctx.inputsChanged = null;
        }
        if (session === this.#session) break;
      }
      this.#setStatus('starting');
    }
    await this.#waitReady(ctx);
    const [companderD, faustRMS] = await this.#ask(ctx, '[~mxModels[\\CompanderD], ~mxModels[\\FaustRMS]]');
    await this.#alive(ctx);
    this.#models = { Compander: true, CompanderD: Boolean(companderD), FaustRMS: Boolean(faustRMS) };

    this.#setStatus('restoring');
    const warmResponse = this.#warmResponseRenderer().catch((error) =>
      this.#journalAppend('service', 'Préchauffage de la mesure : ' + error.message),
    );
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
    await this.#restoreVst(ctx, this.#session);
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
      // Libérer les processus VST avant de demander à scsynth de finaliser le fichier audio.
      if (this.#ctx?.vst) {
        await this.#saveVstPrograms().catch((error) =>
          this.#journalAppend('service', 'Dernier état VST3 conservé : ' + error.message),
        );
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
      if (!['stopped', 'failed', 'waitingTimox'].includes(this.#status)) return this.#applyMutation(fn);
      // The audio graph is restored from the latest saved session once the driver is ready.
      const { session } = fn(structuredClone(this.#session), { meterIdFor: () => 0 });
      assertSessionFitsSizing(session, this.#sizing);
      this.#store.save(session);
      this.#commitSession(session);
      this.#rebuildMeterIds();
      this.#ctx?.inputsChanged?.();
      return structuredClone(session);
    });
  }

  #serializeMutation(fn) {
    const job = this.#mutations.then(fn);
    this.#mutations = job.catch(() => {});
    return job;
  }

  async validateProcessingVariant(variant) {
    const expression = buildVariant(variant, 2);
    this.#assertMutable();
    const ctx = this.#ctx;
    await ctx.queue.run(`(${expression}).asBytes`);
    if (this.#ctx !== ctx) throw this.#notRunning('arrêt pendant la compilation');
  }

  vstAvailable() {
    return this.#status === 'running' && Boolean(this.#ctx?.vstExtension);
  }
  vstInserts(sourceId) {
    const records = this.#ctx?.vst?.list(sourceId) ?? [];
    const steps = vstChains(this.#session).find((l) => l.sourceId === sourceId)?.steps ?? [];
    if (this.#status === 'running' && !this.#ctx?.vstExtension) {
      return steps
        .filter((s) => s.type === 'vst3')
        .map((s) => ({
          instanceId: s.id,
          sourceId,
          pluginPath: s.plugin.path,
          classId: s.plugin.classId,
          name: s.plugin.name,
          beforeStage: 'mix',
          bypass: s.bypass,
          generation: null,
          status: 'failed',
          reason: 'Extension VST3 indisponible.',
          directConfirmed: true,
        }));
    }
    const positions = new Map(steps.map((step, i) => [step.id, i]));
    for (const record of records) {
      const i = positions.get(record.instanceId);
      if (i === undefined) continue;
      record.bypass = steps[i].bypass;
      record.beforeStep = steps[i + 1]?.id;
      record.beforeStage = steps.slice(i + 1).find((s) => s.type === 'processing')?.stage ?? record.beforeStage;
    }
    return records.sort(
      (a, b) => (positions.get(a.instanceId) ?? Infinity) - (positions.get(b.instanceId) ?? Infinity),
    );
  }

  #vstAnchor(lane, index, rack) {
    const live = new Set(
      rack
        .list(lane.sourceId)
        .filter((r) => ['active', 'unresponsive'].includes(r.status))
        .map((r) => r.instanceId),
    );
    const anchor = lane.steps
      .slice(index)
      .find(
        (s) =>
          (s.type === 'processing' && s.settings.inserted !== false && (!s.custom || !s.bypass)) ||
          (s.type === 'splitter' && !s.bypass) ||
          (s.type === 'vst3' && live.has(s.id)),
      );
    if (anchor?.custom) return anchor.id;
    return anchor?.stage ?? anchor?.id ?? lane.writer ?? 'mix';
  }

  openVst(sourceId, instanceId, pluginPath, beforeStep) {
    return this.#serializeMutation(async () => {
      this.#assertMutable();
      const source = this.#session.sources.find(({ id }) => id === sourceId);
      if (!source) throw new ApiError('NOT_FOUND', 404, 'Source inconnue.');
      if (!this.vstAvailable())
        throw new ApiError('MODEL_UNAVAILABLE', 409, 'Extension VST3 indisponible sur ce moteur.');
      const ctx = this.#ctx;
      const rack = await this.#ensureVst(ctx);
      const lane = this.#session.lanes.find((l) => l.sourceId === sourceId);
      const saved = lane.steps.find((s) => s.id === instanceId && s.type === 'vst3');
      const position = saved
        ? lane.steps.indexOf(saved)
        : lane.steps.findIndex((s) => (beforeStep ? s.id === beforeStep : s.stage === 'mix'));
      if (position < 0) throw new ApiError('NOT_FOUND', 404, 'Étape de destination VST3 inconnue.');
      if (!saved && lane.steps[position].stage === 'input')
        throw new ApiError('VALIDATION', 400, 'Le signal de la source est disponible après son entrée.');
      const missing = saved && rack.list(sourceId).find((r) => r.instanceId === instanceId && r.status === 'missing');
      if (missing) await rack.remove(sourceId, instanceId);
      let opened;
      try {
        opened = await rack.open(
          sourceId,
          instanceId,
          pluginPath,
          missing ? saved : undefined,
          this.#vstAnchor(lane, position + (saved ? 1 : 0), rack),
          Boolean(missing),
        );
        if (opened.created) {
          const record = opened.record;
          const program = await rack.saveProgram(sourceId, instanceId, record.generation);
          const next = this.session(),
            steps = next.lanes.find((l) => l.id === lane.id).steps;
          const index = steps.findIndex((s) => s.id === instanceId);
          const step = {
            id: instanceId,
            type: 'vst3',
            bypass: record.bypass,
            plugin: { classId: record.classId, path: record.pluginPath, name: record.name, ...program },
          };
          steps.splice(position, index < 0 ? 0 : 1, step);
          this.#persistVst(next, ctx);
        }
        return { ...opened, record: this.vstInserts(sourceId).find((r) => r.instanceId === instanceId) };
      } catch (error) {
        if (opened?.created || (missing && rack.list(sourceId).some((r) => r.instanceId === instanceId)))
          await rack.remove(sourceId, instanceId);
        if (missing) rack.unavailable(sourceId, saved, new ApiError('NOT_FOUND', 404, missing.reason));
        throw error;
      }
    });
  }

  async #ensureVst(ctx) {
    ctx.vst ??= new VstInserts({
      supervisor: await this.#vstSupervisorFactory(),
      scsynthPid: this.#scsynthPid,
      hostExecutable: path.join(ctx.vstExtension, 'plugins', 'host.exe'),
      catalog: this.vstCatalog,
      run: (code) => ctx.queue.run(code, { result: true }),
      log: (message) => this.#journalAppend('service', message),
      changed: (target) => {
        this.#invalidateResponse(target);
        this.emit('vstState');
      },
    });
    if (this.#ctx !== ctx) {
      await ctx.vst.dispose();
      throw this.#notRunning('ouverture VST3 interrompue');
    }
    return ctx.vst;
  }

  #persistVst(next, ctx) {
    if (this.#ctx !== ctx) throw this.#notRunning('sauvegarde VST3 interrompue');
    const updated = materialize(next, this.#session);
    this.#store.save(updated);
    this.#commitSession(updated);
  }

  async #restoreVst(ctx, session, strictId) {
    for (const lane of vstChains(session)) {
      for (const step of lane.steps.filter((s) => s.type === 'vst3').reverse()) {
        if (!ctx.vstExtension) {
          if (step.id === strictId) throw new ApiError('MODEL_UNAVAILABLE', 409, 'Extension VST3 indisponible.');
          continue;
        }
        const rack = await this.#ensureVst(ctx);
        if (rack.list(lane.sourceId).some((r) => r.instanceId === step.id)) continue;
        try {
          const { record } = await rack.open(
            lane.sourceId,
            step.id,
            step.plugin.path,
            step,
            this.#vstAnchor(lane, lane.steps.indexOf(step) + 1, rack),
          );
          if (step.id === strictId)
            Object.assign(step.plugin, await rack.saveProgram(lane.sourceId, step.id, record.generation));
        } catch (error) {
          if (step.id === strictId) {
            if (rack.list(lane.sourceId).some((r) => r.instanceId === step.id))
              await rack.remove(lane.sourceId, step.id);
            throw error;
          }
          rack.unavailable(lane.sourceId, step, error);
        }
      }
    }
  }

  async #saveVstPrograms(onlyId) {
    const ctx = this.#ctx,
      rack = ctx?.vst;
    if (!rack) return;
    const updates = new Map();
    for (const lane of vstChains(this.#session)) {
      for (const instance of rack
        .list(lane.sourceId)
        .filter((r) => r.status === 'active' && (!onlyId || r.instanceId === onlyId))) {
        const step = lane.steps.find((s) => s.type === 'vst3' && s.id === instance.instanceId);
        if (!step) continue;
        const program = await rack.saveProgram(lane.sourceId, instance.instanceId, instance.generation);
        if (step.plugin.state !== program.state || !isDeepStrictEqual(step.plugin.parameters, program.parameters))
          updates.set(step.id, program);
      }
    }
    if (updates.size) {
      const next = this.session();
      for (const lane of vstChains(next))
        for (const step of lane.steps)
          if (step.type === 'vst3' && updates.has(step.id)) Object.assign(step.plugin, updates.get(step.id));
      this.#persistVst(next, ctx);
    }
  }

  presetSession() {
    return this.#serializeMutation(async () => {
      await this.#saveVstPrograms();
      return this.session();
    });
  }

  vstControls(source, instance, generation, index, value) {
    if (index === undefined) return this.#vstRack().controls(source, instance, generation);
    return this.#serializeMutation(async () => {
      const result = await this.#vstRack().controls(source, instance, generation, index, value);
      await this.#saveVstPrograms(instance);
      return result;
    });
  }

  vstEditor(source, instance, generation, visible) {
    return this.#serializeMutation(async () => {
      await this.#vstRack().editor(source, instance, generation, visible);
      if (!visible) await this.#saveVstPrograms(instance);
    });
  }

  #vstRack() {
    this.#assertMutable();
    if (!this.#ctx.vst) throw new ApiError('NOT_FOUND', 404, 'Instance VST3 inconnue.');
    return this.#ctx.vst;
  }

  ejectVst(sourceId, instanceId, generation) {
    // Une commande dans la file sclang peut déjà attendre le plug-in bloqué.
    return this.#vstRack().eject(sourceId, instanceId, generation);
  }

  removeVst(sourceId, instanceId) {
    return this.#serializeMutation(async () => {
      const next = this.session(),
        lane = next.lanes.find((l) => l.sourceId === sourceId);
      const index = lane?.steps.findIndex((s) => s.type === 'vst3' && s.id === instanceId) ?? -1;
      const ctx = this.#ctx;
      this.#assertMutable();
      if (ctx.vst || index < 0) await this.#vstRack().remove(sourceId, instanceId);
      if (index >= 0) {
        lane.steps.splice(index, 1);
        try {
          this.#persistVst(next, ctx);
        } catch (error) {
          if (ctx === this.#ctx) await this.#restoreVst(ctx, this.#session);
          throw error;
        }
      }
    });
  }

  setPanic(enabled) {
    return this.#serializeMutation(async () => {
      this.#assertMutable();
      const ctx = this.#ctx;
      await ctx.queue.run(`~mxOutputGroup.run(${!enabled}); ~mxSync.(~mxServer)`);
      if (this.#ctx !== ctx) throw this.#notRunning('arrêt pendant la coupure des sorties');
      ctx.panic = enabled;
      this.emit('state', this.state());
    });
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

  /** Couloirs analysés par la colonne Spectre ; vide tant que le moteur ne tourne pas. */
  laneSpectrumState() {
    const ctx = this.#status === 'running' ? this.#ctx : null;
    return {
      laneIds: [...(ctx?.laneSpectrum ?? [])],
      unplaced: [...(ctx?.laneSpectrumUnplaced ?? [])],
      bandsHz: [...LANE_SPECTRUM_BANDS_HZ],
      rateHz: LANE_SPECTRUM_RATE_HZ,
    };
  }

  /** Remplace l'ensemble des couloirs analysés. Un ensemble vide arrête toute analyse. */
  setLaneSpectrum(laneIds) {
    return this.#serializeMutation(async () => {
      const unknown = laneIds.find((id) => !this.#session.lanes.some((lane) => lane.id === id));
      if (unknown) throw new ApiError('NOT_FOUND', 404, `Couloir inconnu : ${unknown}.`);
      const wanted = new Set(laneIds);
      const ctx = this.#ctx;
      const active = this.#status === 'running' ? ctx?.laneSpectrum : undefined;
      if (!wanted.size && !active?.size) return this.laneSpectrumState();
      this.#assertMutable();
      const reply = await ctx.queue.run(laneSpectrumCode(this.#session, wanted));
      if (this.#ctx !== ctx) throw this.#notRunning('arrêt pendant la commande');
      if (!this.#acceptLaneSpectrum(ctx, wanted, reply))
        throw new ApiError('SC_COMMAND_FAILED', 502, `Analyse des couloirs refusée : ${String(reply).slice(7)}`);
      return this.laneSpectrumState();
    });
  }

  /** Retient la réponse de ~mxLaneSpectrumSet ; faux si sclang a tout retiré après un échec. */
  #acceptLaneSpectrum(ctx, wanted, reply) {
    const text = String(reply ?? '');
    if (text.startsWith('failed|')) {
      ctx.laneSpectrum = new Set();
      ctx.laneSpectrumUnplaced = [];
      this.#journalAppend('service', `analyse des couloirs arrêtée : ${text.slice(7)}`);
      return false;
    }
    ctx.laneSpectrum = wanted;
    ctx.laneSpectrumUnplaced = text.startsWith('ok|') && text.length > 3 ? text.slice(3).split(',') : [];
    return true;
  }

  #assertMutable() {
    if (this.#status === 'running') return;
    if (this.#status === 'stopped' || this.#status === 'failed') {
      throw new ApiError('ENGINE_NOT_RUNNING', 409, "Le moteur n'est pas démarré.");
    }
    throw busy("Le moteur change d'état ; mutation refusée pour l'instant.");
  }

  async #applyMutation(fn) {
    this.#assertMutable();
    const ctx = this.#ctx;
    const meterIds = new Map(this.#meterIds);
    let next = this.#nextMeterId;
    const meterIdFor = (sourceId) => {
      if (!meterIds.has(sourceId)) meterIds.set(sourceId, next++);
      return meterIds.get(sourceId);
    };
    const {
      session: requested,
      code,
      replaceAllSources,
      rollbackCode,
      strictVst,
    } = fn(structuredClone(this.#session), { meterIdFor });
    const session = materialize(requested, this.#session);
    const processingCode = [
      code,
      sourceLaneCode(session, this.#session, replaceAllSources),
      outputLaneCode(session, this.#session, replaceAllSources),
      variantSessionCode(session, this.#session),
      laneVstOrderCode(session, this.#session),
      laneSendCode(session, this.#session),
      laneSplitterCode(session, this.#session, replaceAllSources),
    ]
      .filter(Boolean)
      .join('; ');
    // Les nœuds d'analyse suivent la fin des couloirs : reconstruits dans la même commande que la mutation.
    const spectrumLanes = new Set(
      [...(ctx.laneSpectrum ?? [])].filter((id) => session.lanes.some((lane) => lane.id === id)),
    );
    const spectrumCode = processingCode && ctx.laneSpectrum?.size ? laneSpectrumCode(session, spectrumLanes) : '';
    // Les options de scsynth sont figées au boot : une mutation au-delà du dimensionnement est refusée.
    assertSessionFitsSizing(session, this.#sizing);
    const routing = (s) => s.sources.map(({ id, name, inputs }) => ({ id, name, inputs }));
    const portsChanged =
      !isDeepStrictEqual(routing(session), routing(this.#session)) ||
      (session.sources.length > 0 &&
        ['master', 'cue'].some((id) => session.outputChannels[id] !== this.#session.outputChannels[id]));

    let dispatched = false;
    let acknowledged = false;
    const removedVstSources = new Set(replaceAllSources ? session.sources.map((s) => s.id) : []);
    try {
      if (ctx.vst) {
        const nextChains = new Map(vstChains(session).map((chain) => [chain.sourceId, chain]));
        for (const chain of vstChains(this.#session)) {
          const next = nextChains.get(chain.sourceId);
          const rebuilt =
            replaceAllSources ||
            !next ||
            next.lane?.id !== chain.lane?.id ||
            laneSplitterCode(session, this.#session, false, chain.lane.id).includes('~mxLaneInstall.');
          for (const record of ctx.vst.list(chain.sourceId)) {
            const index = next?.steps.findIndex((s) => s.id === record.instanceId) ?? -1;
            const oldIndex = chain.steps.findIndex((s) => s.id === record.instanceId);
            if (
              rebuilt ||
              index < 0 ||
              (strictVst === record.instanceId && chain.steps[oldIndex + 1]?.id !== next.steps[index + 1]?.id)
            ) {
              await ctx.vst.remove(chain.sourceId, record.instanceId);
              removedVstSources.add(chain.sourceId);
            }
          }
        }
        for (const before of this.#session.sources) {
          const after = session.sources.find((source) => source.id === before.id);
          if (replaceAllSources || !after || !sameInputRouting(before, after)) {
            removedVstSources.add(before.id);
            for (const insert of ctx.vst.list(before.id)) await ctx.vst.remove(before.id, insert.instanceId);
          }
        }
      }
      if (processingCode) {
        dispatched = true;
        const reply = await ctx.queue.run(spectrumCode ? `${processingCode}; ${spectrumCode}` : processingCode);
        acknowledged = true;
        if (spectrumCode) this.#acceptLaneSpectrum(ctx, spectrumLanes, reply);
      }
      if (this.#ctx !== ctx) throw this.#notRunning('arrêt pendant la commande');
      await this.#restoreVst(ctx, session, strictVst);
      this.#store.save(session);
    } catch (error) {
      if (this.#ctx !== ctx) throw this.#notRunning('arrêt pendant la commande');
      try {
        if (dispatched && !(acknowledged || error.acknowledged)) throw error;
        if (ctx.vst) {
          if (strictVst) {
            const chain = vstChains(session).find((c) => c.steps.some((s) => s.id === strictVst));
            if (chain && ctx.vst.list(chain.sourceId).some((r) => r.instanceId === strictVst))
              await ctx.vst.remove(chain.sourceId, strictVst);
          }
          for (const id of removedVstSources)
            for (const insert of ctx.vst.list(id)) await ctx.vst.remove(id, insert.instanceId);
        }
        if (dispatched && this.#ctx === ctx) {
          const restore = [
            rollbackCode,
            restoreSessionCode(this.#session, session, this.#meterIds, ctx.viz),
            variantSessionCode(this.#session, session),
            laneVstOrderCode(this.#session, session),
            laneSendCode(this.#session, session),
            laneSplitterCode(this.#session, session, replaceAllSources),
          ]
            .filter(Boolean)
            .join('; ');
          if (restore) await ctx.queue.run(`${restore}; ~mxSync.(~mxServer)`);
          if (restore && ctx.laneSpectrum?.size)
            this.#acceptLaneSpectrum(
              ctx,
              ctx.laneSpectrum,
              await ctx.queue.run(laneSpectrumCode(this.#session, ctx.laneSpectrum)),
            );
        }
        await this.#restoreVst(ctx, this.#session);
      } catch (restoreError) {
        if (this.#ctx === ctx) {
          const message = `Rétablissement audio non confirmé : ${restoreError.message}`;
          this.#failInternal(new Error(message));
          throw new ApiError('SC_COMMAND_FAILED', 502, message);
        }
      }
      if (this.#ctx !== ctx) throw this.#notRunning('arrêt pendant le rétablissement');
      throw error;
    }
    if (this.#ctx !== ctx) throw this.#notRunning('arrêt pendant la commande');
    const alive = new Set(session.sources.map((s) => s.id));
    for (const id of [...meterIds.keys()]) if (!alive.has(id)) meterIds.delete(id);
    for (const id of ctx.viz?.keys() ?? []) if (!alive.has(id)) ctx.viz.delete(id);
    for (const id of ctx.laneSpectrum ?? [])
      if (!session.lanes.some((lane) => lane.id === id)) ctx.laneSpectrum.delete(id);
    this.#meterIds = meterIds;
    this.#nextMeterId = next;
    this.#commitSession(session);
    if (portsChanged) {
      this.#publishTimoxInputs(session).catch((error) => {
        if (this.#ctx === ctx && this.#session === session)
          this.#journalAppend('timoxVasio', 'Activation des entrées en attente : ' + error.message);
      });
    }
    return structuredClone(session);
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
          if (ctx === this.#ctx) {
            for (const [id, stage, def] of JSON.parse(result)) definitions.set(`${id}:${stage}`, def);
          }
        } catch (error) {
          definitions.clear();
          this.#journalAppend('service', `Modèles chargés non confirmés : ${error.message}`);
        }
      }
      return { session, status: this.#status, definitions };
    });
  }

  #invalidateResponse(target) {
    const revision = ++this.#responseSequence;
    if (Object.hasOwn(this.#session.outputs, target) || this.#session.sources.some((s) => s.id === target))
      this.#responseRevisions.set(target, revision);
    else this.#responseRevisions.delete(target);
    for (const key of [target, target + '/preview']) {
      this.#responseCache.get(key)?.controller.abort();
      this.#responseCache.delete(key);
    }
    this.emit('response.changed', { target, revision });
  }

  async #warmResponseRenderer() {
    if (!this.#renderImpulse.warm) return;
    const sizes = [
      ...Object.keys(this.#session.outputs).map((id) => responseSettings(this.#session, id, true)),
      ...this.#session.sources.map((s) => responseSettings(this.#session, s.id, false)),
    ];
    await this.#renderImpulse.warm({
      width: Math.max(2, ...sizes.map((s) => s.width)),
      requiredAudioBuses: Math.max(0, ...sizes.map((s) => s.requiredAudioBuses)),
      sampleRate: this.#audioClock.sampleRate,
      blockSize: this.#serverOptions().blockSize,
      executable: process.platform === 'win32' ? path.join(this.#scDir, 'scsynth.exe') : 'scsynth',
    });
  }

  async measureResponse(target, output, points, overrides = null) {
    const settings = responseSettings(this.#session, target, output, overrides ?? {});
    const ctx = this.#ctx;
    if (!ctx || this.#status !== 'running') throw this.#notRunning('mesure impulsionnelle');
    const revision = this.#responseRevisions.get(target) ?? 0;
    const sampleRate = Math.round(this.#audioClock?.sampleRate || this.runtime()?.sampleRateActual || 0);
    if (!(sampleRate > 0)) throw busy('Fréquence de session indisponible.');
    if (!output && this.vstInserts(target).some((insert) => !insert.directConfirmed))
      throw busy('La réponse avec un insert VST3 actif ne peut pas être reproduite hors ligne.');
    const key = target + (overrides ? '/preview' : '');
    const fingerprint = JSON.stringify([revision, sampleRate, settings.preview]);
    let job = this.#responseCache.get(key);
    if (job?.fingerprint !== fingerprint) {
      job?.controller.abort();
      const controller = new AbortController();
      const prepare = (file, duration) =>
        this.#serializeMutation(() => {
          if (ctx !== this.#ctx || revision !== (this.#responseRevisions.get(target) ?? 0))
            throw busy('La cible a changé.');
          const script = JSON.stringify(fwd(path.join(SC_DIR, 'response-score.scd')));
          return this.diagnostic(
            script +
              '.load.value(' +
              [JSON.stringify(target), output, previewCode(settings.preview), JSON.stringify(fwd(file)), duration].join(
                ', ',
              ) +
              ')',
          );
        });
      const executable = process.platform === 'win32' ? path.join(this.#scDir, 'scsynth.exe') : 'scsynth';
      job = {
        fingerprint,
        controller,
        render: this.#renderImpulse({
          output,
          width: settings.width,
          requiredAudioBuses: settings.requiredAudioBuses,
          sampleRate,
          blockSize: computeServerOptions(this.#sizing).blockSize,
          prepare,
          executable,
          signal: controller.signal,
        }),
      };
      this.#responseCache.set(key, job);
    }
    let wave;
    try {
      wave = await job.render;
    } catch (error) {
      if (this.#responseCache.get(key) === job) this.#responseCache.delete(key);
      if (job.controller.signal.aborted) throw busy('Mesure remplacée ou moteur arrêté.');
      if (error instanceof ApiError) throw error;
      throw new ApiError('SC_COMMAND_FAILED', 502, error.message);
    }
    if (job.controller.signal.aborted || this.#ctx !== ctx) throw busy('Mesure remplacée ou moteur arrêté.');
    if (job.result?.points.length !== points)
      job.result = measuredResponse(wave, { target, revision, sampleRate, output, points, ...settings });
    return job.result;
  }

  #spectrumMeasurement = null;
  async signalTopology() {
    // Temporary measurement taps must not enter the topology returned to other windows.
    if (this.#spectrumMeasurement) await this.#spectrumMeasurement.catch(() => {});
    return this.#serializeMutation(() => this.#readSignalTopology());
  }

  async moveTopology(operation, request) {
    if (this.#spectrumMeasurement) await this.#spectrumMeasurement.catch(() => {});
    return this.#serializeMutation(async () => {
      const snapshot = await this.#readSignalTopology();
      const plan = topologyMove(this.#session, snapshot, request);
      if (operation === 'targets') return plan;
      const { session, ...preview } = plan;
      if (operation === 'preview') return preview;
      await this.#applyMutation(() => ({ session }));
      return { topology: await this.#readSignalTopology(), inverse: plan.inverse };
    });
  }

  async stageSpectrum({ revision, id, nodeId, input, output }) {
    if (this.#spectrumMeasurement) throw busy('Une acquisition spectrale est en cours.');
    const ctx = this.#ctx;
    const job = this.#serializeMutation(async () => {
      const snapshot = await this.#readSignalTopology();
      const node = snapshot.nodes.find((n) => n.id === id && n.nodeId === nodeId);
      if (!node || snapshot.status !== 'running' || snapshot.revision !== revision || this.#ctx !== ctx)
        throw busy('Le graphe a changé. Actualiser le relevé.');
      const contains = (ports, bus) => ports.some((p) => bus >= p.first && bus < p.first + p.width);
      if (!contains(node.reads, input) || !contains(node.writes, output))
        throw new ApiError('VALIDATION', 400, 'Choisir un canal lu et un canal écrit par cet étage.');
      return beginStageSpectrum((code) => this.diagnostic(code), nodeId, input, output);
    }).then((capture) => capture.finish());
    this.#spectrumMeasurement = job;
    try {
      const frame = await job;
      if (ctx !== this.#ctx || this.#status !== 'running') throw this.#notRunning('arrêt pendant la mesure spectrale');
      return frame;
    } finally {
      this.#spectrumMeasurement = null;
    }
  }

  async #readSignalTopology() {
    const empty = (status) => ({
      status,
      revision: null,
      capturedAt: null,
      groups: [],
      nodes: [],
      buses: [],
      edges: [],
      orphans: [],
    });
    const ctx = this.#ctx;
    if (!ctx || this.#status !== 'running') return empty('unavailable');
    const query = (code) => ctx.queue.run(code, { result: true });
    const before = await this.nodeTree();
    const { definitions, controls, identities } = await readTopologyPorts(before, query, this.#session);
    if (ctx !== this.#ctx || this.#status !== 'running') return empty('unavailable');
    const after = await this.nodeTree();
    if (ctx !== this.#ctx || this.#status !== 'running') return empty('unavailable');
    if (JSON.stringify(before) !== JSON.stringify(after)) return empty('stale');
    const sources = describeSources(this.#session.sources, this.cachedInputDevice());
    const hints = new Map();
    const observed = new Map(after.nodes.map((node) => [node.nodeId, node.synthDef]));
    const returns = new Map(
      identities
        .filter(([, , , stage]) => stage === 'vstReturn')
        .map(([node, , , , instance]) => [instance, controls.get(node)?.bypass]),
    );
    for (const [node, scope, target, stage, instance] of identities) {
      const source = sources.find((s) => s.id === target);
      const name = source?.displayName ?? target;
      const id = [scope, target, stage, instance].map(encodeURIComponent).join('/');
      const label = stage ? (SIGNAL_STAGE_LABELS[stage] ?? stage) : name;
      const kind = stage ? (SIGNAL_STAGE_KINDS.get(stage) ?? 'synth') : 'group';
      const hint = { label, kind };
      if (source && (!stage || stage === 'input')) {
        hint.inputs = source.inputs.map((input) => ({ ...input, label: name + ' · ' + input.displayName }));
        if (stage) hint.label += ' · ' + source.inputs.map((input) => input.displayName).join(' · ');
      }
      if (stage) {
        const insert = instance && ctx.vst?.list(target).find((i) => i.instanceId === instance);
        const active = processingActive(stage, observed.get(node), controls.get(node), insert, returns.get(instance));
        if (active !== undefined) hint.processingActive = active;
        Object.assign(hint, { alignKey: stage, alignLabel: label });
        const sheets =
          stage === 'inputGain'
            ? ['input']
            : stage === 'dyn'
              ? ['bandCompressor']
              : stage === 'base'
                ? ['eq', 'infraHpf', 'sideHpf', 'clipper', 'mix']
                : ['writer', 'vst', 'vstReturn'].includes(stage)
                  ? []
                  : [stage];
        hint.sheets = sheets.map((key) => ({ scope, target, stage: key }));
        if (hint.sheets.length) hint.settingsLink = hint.sheets[0];
        if (instance && (stage === 'vst' || stage === 'vstReturn'))
          hint.settingsLink = { scope: 'insert', target, stage, instanceId: instance };
        if (scope === 'source' && stage === 'inputGain') hint.instrumented = { event: 'sourceMeter', target };
        if (scope === 'output' && stage === 'writer') hint.instrumented = { event: 'outputMeter', target };
      }
      hints.set(node, { id, hints: hint });
    }
    for (const node of after.nodes) node.controls = controls.get(node.nodeId);
    const model = projectTopology(after, definitions, hints, computeServerOptions(this.#sizing).numOutputBusChannels);
    const revisions = this.#session.lanes.map((lane) => [lane.id, lane.revision]);
    const revision = createHash('sha256')
      .update(JSON.stringify([model, revisions]))
      .digest('hex');
    return { status: 'running', moveSupported: true, revision, capturedAt: new Date().toISOString(), ...model };
  }

  signalGraph() {
    return this.#serializeMutation(async () => {
      const unavailable = { status: 'unavailable', groups: [], connections: [] };
      const ctx = this.#ctx;
      if (this.#status !== 'running') return unavailable;
      const groups = [];
      const connections = [];
      const sends = [];
      const targets = [
        ...describeSources(this.#session.sources, this.cachedInputDevice()).map(({ id, displayName, inputs }) => ({
          id,
          label: displayName,
          inputs,
          output: false,
        })),
        { id: 'master', label: 'Master', output: true },
        { id: 'cue', label: 'Cue', output: true },
      ];
      for (const { id, label, output, inputs } of targets) {
        let payload;
        try {
          payload = await ctx.queue.run(`~mxSignalLane.(${JSON.stringify(id)}, ${output})`, { result: true });
        } catch (error) {
          this.#journalAppend('service', `Graphe du signal non confirmé : ${error.message}`);
          return unavailable;
        }
        if (ctx !== this.#ctx || this.#status !== 'running') return unavailable;
        const [groupId, bus, width, sum, channel, rows] = JSON.parse(payload);
        const lanes = [];
        const routing = output
          ? `sorties ${channel}–${channel + width - 1}`
          : 'entrées ' +
            inputs.map((i) => (i.width === 1 ? i.first : i.first + '–' + (i.first + i.width - 1))).join(', ');
        const privateLane = {
          id: String(bus),
          label: `Bus privé ${bus}–${bus + width - 1} · ${routing}`,
          width,
          nodes: [],
        };
        if (output) lanes.push({ id: String(sum), label: `Somme ${label} · bus ${sum}–${sum + 1}`, width, nodes: [] });
        lanes.push(privateLane);
        const writers = new Map();
        const inserts = this.vstInserts(id);
        for (const [nodeId, stage, synthDef, inputBus, outputBuses, instanceId, dryBus] of rows) {
          const insert = instanceId && inserts.find((item) => item.instanceId === instanceId);
          let lane = output && stage === 'base' ? lanes[0] : privateLane;
          if (stage === 'vst') {
            lane = {
              id: String(outputBuses[0]),
              label: `Retour VST3 · bus ${outputBuses[0]} · ${insert?.name ?? synthDef}`,
              width,
              nodes: [],
            };
            lanes.push(lane);
          }
          const to = String(nodeId);
          const label =
            stage === 'vstReturn'
              ? `Direct / effet · ${insert?.name ?? synthDef}`
              : (insert?.name ?? SIGNAL_STAGE_LABELS[stage] ?? stage);
          lane.nodes.push({ id: to, stage, label, kind: stage === 'vst' ? 'vst3' : 'native', synthDef });
          for (const read of new Set([inputBus, dryBus])) {
            if (!Number.isInteger(read) || read < 0) continue;
            if (output && stage === 'base') {
              for (const { from, buses } of sends) {
                if (buses.includes(read)) connections.push({ from, to, busId: String(read) });
              }
            } else if (writers.has(read)) {
              connections.push({ from: writers.get(read), to, busId: String(read) });
            }
          }
          for (const written of outputBuses) writers.set(written, to);
          if (!output && stage === 'mix') sends.push({ from: to, buses: outputBuses });
        }
        groups.push({ id, label, groupId, lanes });
      }
      return { status: 'running', groups, connections };
    });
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
