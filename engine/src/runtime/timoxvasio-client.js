import fs from 'node:fs';
import path from 'node:path';
import { spawn } from 'node:child_process';
import { EventEmitter } from 'node:events';
import WebSocket from 'ws';
import { ApiError } from '../contract/errors.js';
import { listProcessesWindows } from './process-registry.js';
import { describeSources } from '../session/source-inputs.js';

/** Version de l'API TimoxVasio visée (GET /api/v1/state, champ apiVersion). Aucune autre version n'est acceptée. */
export const TIMOXVASIO_API_VERSION = '2.0';
export const DEFAULT_TIMOXVASIO_URL = 'http://127.0.0.1:52525';
export const DEFAULT_TIMOXVASIO_ENGINE_EXE =
  'C:\\Program Files\\TimoxVasio\\resources\\backend\\TimoxVirtualAsioEngine.exe';
export const HOST_ROLE = 'timoxvasio-host';

const notReady = (message) => new ApiError('TIMOXVASIO_NOT_READY', 409, message);
const positiveInt = (v) => Number.isInteger(v) && v > 0;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const normCommand = (c) =>
  String(c ?? '')
    .replaceAll('"', '')
    .trim()
    .toLowerCase();

export function reportedInputs(session, device) {
  return describeSources(session.sources, device).flatMap((source) =>
    source.inputs.map((input) => ({
      id: input.id,
      name: (source.inputs.length === 1 && !input.name
        ? source.displayName
        : source.displayName + ' · ' + input.displayName
      ).slice(0, 128),
      inputChannels: Array.from({ length: input.width }, (_, i) => input.first + i),
      gain: (source.processing?.input?.gain ?? 1) * (source.processing?.mix?.volume ?? 1),
      mute: source.processing?.mix?.mute ?? false,
    })),
  );
}

/** Projection déclarative ; SCMixer conserve le traitement DSP. */
export function timoxRoutingPayload(session, processId, processStart, device) {
  const sources = reportedInputs(session, device);
  const strips = new Map(
    session.sources.flatMap((source) => describeSources([source], device)[0].inputs.map((input) => [input.id, source])),
  );
  return {
    clientId: 'scmixer',
    processId,
    processName: 'scsynth.exe',
    displayName: 'SCMixer',
    ...(processStart ? { processStart } : {}),
    sources,
    outputs: ['master', 'cue'].map((id) => ({
      id,
      name: id === 'master' ? 'Master' : 'Cue',
      outputChannels: [session.outputChannels[id], session.outputChannels[id] + 1],
      gain: session.outputs?.[id]?.mix.volume ?? 1,
    })),
    // Les départs Master et Cue sont post-fader et post-mute.
    routes: sources.flatMap(({ id }) => [
      { sourceId: id, outputId: 'master', gain: 1 },
      { sourceId: id, outputId: 'cue', gain: strips.get(id).processing?.mix?.cue ?? 0 },
    ]),
  };
}

function describeDevice(body, scsynthPid) {
  const driver = body?.virtualDrivers?.find((d) => d.id === 'TimoxVasio');
  const configured = new Map();
  for (const route of body?.configuredRoutes ?? []) {
    const to = /^virtual:TimoxVasio:(\d+)(?:@(\d+))?:input:(\d+)$/i.exec(route.destinationEndpointId);
    if (
      !to ||
      Number(to[1]) !== scsynthPid ||
      (to[2] && driver?.clients?.find((c) => c.pid === scsynthPid)?.processStart !== to[2])
    )
      continue;
    const from = /^virtual:TimoxVasio:(\d+)(?:@(\d+))?:output:\d+$/i.exec(route.sourceEndpointId);
    if (!from) continue;
    const name = driver?.clients
      ?.find((c) => c.pid === Number(from[1]) && (!from[2] || c.processStart === from[2]))
      ?.processName?.replace(/\.exe$/i, '');
    if (!name) continue;
    if (!configured.has(to[3])) configured.set(to[3], new Set());
    configured.get(to[3]).add(name);
  }
  const applicationByChannel = Object.fromEntries(
    [...configured].filter(([, names]) => names.size === 1).map(([channel, names]) => [channel, [...names][0]]),
  );
  return {
    inputChannelCount: positiveInt(driver?.channelsPerDirection) ? driver.channelsPerDirection : null,
    pairAlignment: 'any',
    applicationByChannel,
  };
}

export const OUTPUT_ROUTE_PREFIX = 'scmixer-output-';

/**
 * Paires de sorties du pilote physique sélectionné dans TimoxVasio : canal impair et son voisin.
 * Un pilote dont les capacités ne sont pas lues (capabilitiesKnown false) n'en propose aucune.
 */
export function physicalOutputPairs(state) {
  const driverId = state?.engine?.physicalDriverId ?? null;
  const driver = state?.physicalDrivers?.find((d) => d.id === driverId) ?? null;
  const endpoints = new Map((driver?.outputEndpoints ?? []).map((e) => [e.channel, e]));
  const pairs = [];
  for (const [channel, left] of [...endpoints].sort(([a], [b]) => a - b)) {
    const right = endpoints.get(channel + 1);
    if (channel % 2 === 1 && right)
      pairs.push({ endpointId: left.id, name: `${left.name} / ${right.name}`, channels: [channel, channel + 1] });
  }
  return { driverId, driverName: driver?.name ?? null, pairs };
}

export const FEED_ROUTE_PREFIX = 'scmixer-input-';
const OWNED_PREFIXES = [OUTPUT_ROUTE_PREFIX, FEED_ROUTE_PREFIX];
const owned = (route) => OWNED_PREFIXES.some((prefix) => route.id.startsWith(prefix));

/** Clients ASIO de TimoxVasio (hors scsynth) qui ont alloué des sorties : applications pouvant alimenter une source. */
export function feedingApplications(state) {
  const driver = state?.virtualDrivers?.find((d) => d.id === 'TimoxVasio');
  const byName = new Map();
  for (const client of driver?.clients ?? []) {
    const name = String(client.processName ?? '');
    if (!name || /^scsynth\.exe$/i.test(name) || !client.outputChannels?.length) continue;
    const key = name.toLowerCase();
    if (!byName.has(key))
      byName.set(key, {
        application: name,
        pid: client.pid,
        outputChannels: [...client.outputChannels].sort((a, b) => a - b),
      });
  }
  return [...byName.values()].sort((a, b) => a.application.localeCompare(b.application, 'fr'));
}

/**
 * Compare live and stored ports using PID and process creation time; executable names never identify a port.
 */
function endpointKey(id, clients) {
  const port = /^virtual:TimoxVasio:(\d+)(?:@(\d+))?:(input|output):(\d+)$/i.exec(id);
  if (!port) return id;
  const client = clients.find((c) => c.pid === Number(port[1]));
  const start = port[2] || client?.processStart;
  return start ? `virtual:TimoxVasio:${port[1]}@${start}:${port[3]}:${port[4]}` : id;
}

/**
 * Routes que SCMixer possède dans la configuration TimoxVasio :
 *  - sorties Master et Cue de scsynth vers la paire physique choisie (OUTPUT_ROUTE_PREFIX) ;
 *  - sorties d'une application vers les entrées de scsynth d'une source alimentée (FEED_ROUTE_PREFIX).
 * Les routes des autres applications sont conservées. Une application absente ou ambiguë laisse la source
 * en attente ; les connexions de ses anciennes instances ne sont pas réutilisées.
 * @returns {{ routes: object[], changed: boolean,
 *   status: { master: string, cue: string, feeds: Record<string, 'routed'|'waiting'> } }}
 */
export function plannedRoutes(state, session, processId) {
  const { pairs } = physicalOutputPairs(state);
  const clients = state?.virtualDrivers?.find((d) => d.id === 'TimoxVasio')?.clients ?? [];
  const configured = (state?.configuredRoutes ?? state?.routes ?? []).map(
    ({ id, sourceEndpointId, destinationEndpointId, gainDb, mute }) => ({
      id,
      sourceEndpointId,
      destinationEndpointId,
      gainDb,
      mute,
    }),
  );
  const ours = configured.filter(owned);
  const kept = configured.filter((r) => !owned(r));
  const wanted = [];
  const status = { feeds: {} };
  const route = (id, sourceEndpointId, destinationEndpointId) =>
    wanted.push({ id, sourceEndpointId, destinationEndpointId, gainDb: 0, mute: false });
  for (const output of ['master', 'cue']) {
    const destination = session.outputDestinations?.[output] ?? null;
    const pair = destination && pairs.find((p) => p.endpointId === destination);
    status[output] = !destination ? 'unassigned' : pair ? 'routed' : 'missing';
    if (!pair) continue;
    pair.channels.forEach((channel, side) =>
      route(
        `${OUTPUT_ROUTE_PREFIX}${output}-${side + 1}`,
        `virtual:TimoxVasio:${processId}:output:${session.outputChannels[output] + side}`,
        `physical:${state.engine.physicalDriverId}:output:${channel}`,
      ),
    );
  }
  for (const source of session.sources ?? []) {
    for (const input of source.inputs ?? []) {
      if (!input.feed) continue;
      const candidates = clients.filter(
        (c) => String(c.processName).toLowerCase() === input.feed.application.toLowerCase(),
      );
      const client = candidates.length === 1 ? candidates[0] : null;
      const ready = Array.from({ length: input.width }, (_, i) => input.feed.channel + i).every((channel) =>
        client?.outputChannels?.includes(channel),
      );
      const ids = Array.from({ length: input.width }, (_, i) => `${FEED_ROUTE_PREFIX}${input.id}-${i + 1}`);
      if (ready) {
        status.feeds[input.id] = 'routed';
        ids.forEach((id, i) =>
          route(
            id,
            `virtual:TimoxVasio:${client.pid}:output:${input.feed.channel + i}`,
            `virtual:TimoxVasio:${processId}:input:${input.first + i}`,
          ),
        );
        continue;
      }
      status.feeds[input.id] = 'waiting';
    }
  }
  const key = (r) =>
    [
      r.id,
      endpointKey(r.sourceEndpointId, clients),
      endpointKey(r.destinationEndpointId, clients),
      r.gainDb,
      r.mute,
    ].join('\u001f');
  const current = new Set(ours.map(key));
  const changed = ours.length !== wanted.length || wanted.some((w) => !current.has(key(w)));
  return { routes: [...kept, ...wanted], changed, status };
}

/**
 * Supervision de TimoxVasio au démarrage du moteur.
 *
 * Séquence de `prepare()` :
 *  1. lecture de GET /api/v1/state sur l'URL configurée ; si elle est injoignable, recherche d'un processus hôte :
 *     présent (API injoignable) -> refus, aucun second hôte, aucun arrêt ; absent -> lancement de l'hôte
 *     (sans argument, stdout/stderr séparés) et lecture du port dans l'événement JSON `api.ready` ;
 *  2. apiVersion exactement « 2.0 » ;
 *  3. avec un pilote physique arrêté, engine.start autorise son démarrage à l'attachement du client ;
 *  4. lecture de l'horloge audio (sampleRate, bufferFrames) avant le lancement de scsynth.
 *
 * Propriété : un hôte lancé par ce moteur est inscrit au registre (rôle `timoxvasio-host`, ownedByEngine) pour la
 * seule traçabilité. Le moteur ne l'arrête jamais et n'envoie jamais engine.stop : d'autres clients en dépendent.
 * Le client déclare ses ports après attachement. TimoxVasio reste propriétaire du routage externe.
 */
export class TimoxVasioClient extends EventEmitter {
  #url;
  #fetch;
  #WebSocket;
  #spawn;
  #listHost;
  #exe;
  #exists;
  #registry;
  #t;
  #routingSocket = null;
  #routingReconnect = null;
  #routingPayload = null;
  #manageInputs = false;
  #routingRevision = 0;
  #activation = null;
  #routesReady = true;

  get routesReady() {
    return this.#routesReady;
  }
  #commandSeq = 0;
  #inputDevice = describeDevice(null);

  constructor({
    apiUrl = DEFAULT_TIMOXVASIO_URL,
    registry = null,
    fetchImpl = fetch,
    WebSocketImpl = WebSocket,
    spawnImpl = spawn,
    listHostProcesses,
    engineExe = DEFAULT_TIMOXVASIO_ENGINE_EXE,
    existsImpl = fs.existsSync,
    timeouts = {},
  } = {}) {
    super();
    this.#url = String(apiUrl).replace(/\/+$/, '');
    this.#registry = registry;
    this.#fetch = fetchImpl;
    this.#WebSocket = WebSocketImpl;
    this.#spawn = spawnImpl;
    this.#exe = engineExe;
    this.#exists = existsImpl;
    this.#listHost = listHostProcesses ?? (() => listProcessesWindows(path.win32.basename(engineExe)));
    this.#t = {
      read: 2000,
      ready: 15_000,
      command: 10_000,
      publicationDelay: 100,
      running: 10_000,
      reconfiguring: 5000,
      poll: 250,
      ...timeouts,
    };
  }

  /** URL effective de l'API TimoxVasio (celle configurée, ou celle annoncée par l'hôte lancé). */
  get apiUrl() {
    return this.#url;
  }

  cachedInputDevice() {
    return this.#inputDevice;
  }

  async inputDevice(processId) {
    try {
      const body = await this.#readState();
      this.#inputDevice = describeDevice(body.apiVersion === TIMOXVASIO_API_VERSION ? body : null, processId);
    } catch {
      this.#inputDevice = describeDevice(null);
    }
    return this.#inputDevice;
  }

  async prepareChannels(sclangPid, inputs, outputs) {
    this.#manageInputs = false;
    const reply = await this.#command('client.routing.prepare', { sclangPid, inputs, outputs });
    if (reply.success && reply.result?.accepted && reply.result.inputs === inputs && reply.result.outputs === outputs) {
      this.#manageInputs = reply.result.manageInputs === true;
      return true;
    }
    if (reply.error?.code === 'INVALID_CONFIGURATION' && reply.error?.message === 'Unsupported command') return false;
    throw notReady('Préparation ASIO non confirmée : ' + (reply.error?.message ?? 'capacité différente'));
  }

  async publishInputs(session, processId) {
    if (!positiveInt(processId)) throw notReady('PID scsynth invalide pour déclarer ses entrées TimoxVasio.');
    const sources = reportedInputs(session, this.#inputDevice);
    if (sources.length === 0 && !this.#manageInputs) {
      this.clearRouting();
      return;
    }
    const processStart = this.#routingPayload?.processId === processId ? this.#routingPayload.processStart : undefined;
    const payload = timoxRoutingPayload(session, processId, processStart, this.#inputDevice);
    this.#routesReady = false;
    this.#cancelActivation('Déclaration remplacée par une configuration plus récente.', true);
    this.#routingPayload = payload;
    return new Promise((resolve, reject) => {
      const timer = setTimeout(
        () => this.#cancelActivation('Connexion de routage TimoxVasio non confirmée.'),
        this.#t.command,
      );
      this.#activation = { resolve, reject, timer, phase: 'attach', previous: null };
      this.#connectRouting();
      if (this.#routingSocket?.readyState === this.#WebSocket.OPEN) this.#attached();
    });
  }

  /** Actualisation après persistance et acquittement DSP, sans attendre les callbacks audio. */
  updateRouting(session, processId) {
    if (!positiveInt(processId)) return;
    if (!session.sources.length && !(this.#manageInputs && this.#routingPayload?.processId === processId)) {
      this.clearRouting();
      return;
    }
    const processStart = this.#routingPayload?.processId === processId ? this.#routingPayload.processStart : undefined;
    const payload = timoxRoutingPayload(session, processId, processStart, this.#inputDevice);
    if (JSON.stringify(payload) === JSON.stringify(this.#routingPayload)) return;
    this.#routingPayload = payload;
    const connected = this.#routingSocket?.readyState === this.#WebSocket.OPEN;
    this.#connectRouting();
    if (connected && this.#activation?.phase !== 'attach') this.#sendRouting();
  }

  /** Applications clientes de TimoxVasio pouvant alimenter une source (lecture de GET /api/v1/state). */
  async applications() {
    const body = await this.#readState();
    if (body.unreachable) throw notReady(`TimoxVasio injoignable (${this.#url}) : ${body.unreachable}.`);
    this.#checkBody(body);
    return feedingApplications(body);
  }

  /** État brut de TimoxVasio (GET /api/v1/state), pour l'onglet Routage, lu par le moteur. */
  async routingState() {
    const body = await this.#readState();
    if (body.unreachable) throw notReady(`TimoxVasio injoignable (${this.#url}) : ${body.unreachable}.`);
    this.#checkBody(body);
    return body;
  }

  /** Paires de sorties physiques proposées pour Master et Cue (lecture de GET /api/v1/state). */
  async physicalOutputs() {
    const body = await this.#readState();
    if (body.unreachable) throw notReady(`TimoxVasio injoignable (${this.#url}) : ${body.unreachable}.`);
    this.#checkBody(body);
    return physicalOutputPairs(body);
  }

  /**
   * Crée, remplace ou retire les routes de SCMixer (Master/Cue, sources alimentées) par configuration.apply, sans toucher aux routes
   * des autres applications, ni à l'horloge ni aux ponts WASAPI (champs omis, donc conservés par TimoxVasio).
   * Une révision concurrente (CONFIGURATION_CONFLICT) fait relire l'état et recommencer, trois fois au plus.
   * @returns {Promise<{ master: string, cue: string, feeds: Record<string, string> }>}
   */
  async applyRoutes(session, processId) {
    if (!positiveInt(processId)) throw notReady('PID scsynth invalide pour router ses ports TimoxVasio.');
    for (let attempt = 1; ; attempt++) {
      const body = await this.#readState();
      if (body.unreachable) throw notReady(`TimoxVasio injoignable (${this.#url}) : ${body.unreachable}.`);
      this.#checkBody(body);
      const plan = plannedRoutes(body, session, processId);
      if (!plan.changed) return plan.status;
      const reply = await this.#command('configuration.apply', {
        routes: plan.routes,
        ...(Number.isInteger(body.configurationRevision) && {
          expectedConfigurationRevision: body.configurationRevision,
        }),
      });
      if (reply.success === true) return plan.status;
      if (reply.error?.code !== 'CONFIGURATION_CONFLICT' || attempt >= 3)
        throw notReady(
          `TimoxVasio a refusé les routes de SCMixer : ${reply.error?.code ?? 'erreur'} — ${reply.error?.message ?? 'sans message'}.`,
        );
    }
  }

  clearRouting() {
    this.#routesReady = true;
    this.#routingPayload = null;
    clearTimeout(this.#routingReconnect);
    this.#routingReconnect = null;
    this.#cancelActivation('Déclaration des entrées TimoxVasio annulée.');
    this.#routingSocket?.close();
    this.#routingSocket = null;
  }

  #cancelActivation(reason, replacing = false) {
    const pending = this.#activation;
    if (!pending) return;
    clearTimeout(pending.timer);
    this.#activation = null;
    if (pending.configured) {
      this.#routesReady = !this.#routingPayload;
      if (this.#routingPayload && !replacing) this.emit('routingError', reason);
      return;
    }
    if (pending.background) {
      if (this.#routingPayload) this.emit('routingError', reason);
    } else pending.reject(notReady(reason));
  }

  #connectRouting() {
    if (this.#routingSocket || !this.#routingPayload) return;
    const url = `${this.#url.replace(/^http/, 'ws')}/api/v1/ws?events=devices.changed,clients.activity,client.routing.changed,engine.status`;
    let socket;
    try {
      socket = new this.#WebSocket(url, 'vasio.api.v1');
    } catch (error) {
      this.emit('routingError', `Connexion WebSocket TimoxVasio impossible (${url}) : ${error.message}`);
      this.#scheduleRoutingReconnect();
      return;
    }
    this.#routingSocket = socket;
    socket.on('open', () => {
      if (this.#routingSocket !== socket) return;
      if (this.#activation) this.#attached();
      else this.#sendRouting();
    });
    socket.on('message', (data) => {
      if (this.#routingSocket !== socket) return;
      let message;
      try {
        message = JSON.parse(String(data));
      } catch {
        return;
      }
      if (message?.event) {
        this.#observe(message.event, message.payload);
        return;
      }
      if (message?.id !== 'scmixer-inputs-' + this.#routingRevision) return;
      const active = this.#activation;
      if (active && active.revision !== this.#routingRevision) return;
      if (message.success === false) {
        const reason =
          'Déclaration des entrées TimoxVasio refusée : ' +
          (message.error?.code ?? 'erreur') +
          ' — ' +
          (message.error?.message ?? 'sans confirmation');
        this.#cancelActivation(reason);
        if (!active?.background) this.emit('routingError', reason);
      }
    });
    socket.on('error', (error) => this.emit('routingError', `WebSocket de routage TimoxVasio : ${error.message}`));
    socket.on('close', () => {
      if (this.#routingSocket !== socket) return;
      this.#routingSocket = null;
      this.#routesReady = false;
      if (this.#activation?.background || this.#activation?.configured) {
        clearTimeout(this.#activation.timer);
        this.#activation = null;
      } else if (this.#activation) {
        const { timer, resolve, reject } = this.#activation;
        clearTimeout(timer);
        this.#activation = {
          resolve,
          reject,
          phase: 'attach',
          previous: null,
          timer: setTimeout(() => this.#cancelActivation('Reconnexion TimoxVasio non confirmée.'), this.#t.command),
        };
        this.emit('routingError', 'Confirmation ASIO suspendue pendant la reconnexion TimoxVasio.');
      }
      this.#scheduleRoutingReconnect();
    });
  }

  #scheduleRoutingReconnect() {
    if (!this.#routingPayload || this.#routingReconnect) return;
    this.#routingReconnect = setTimeout(() => {
      this.#routingReconnect = null;
      this.#connectRouting();
    }, 1000);
    this.#routingReconnect.unref?.();
  }

  async #attached() {
    const a = this.#activation;
    try {
      const body = await this.#readState();
      if (this.#activation !== a || a.phase !== 'attach') return;
      const engine = this.#checkBody(body);
      this.#observe('engine.status', engine);
      if (this.#activation === a) this.#observe('devices.changed', body);
    } catch (error) {
      if (this.#activation === a && a.phase === 'attach') this.#cancelActivation(error.message);
    }
  }

  #sendRouting() {
    if (this.#manageInputs && !this.#routingPayload.processStart) {
      this.#activation ??= {
        background: true,
        phase: 'attach',
        timer: setTimeout(() => this.#cancelActivation('Instance scsynth introuvable.'), this.#t.command),
      };
      this.#attached();
      return;
    }
    const revision = ++this.#routingRevision;
    const a = (this.#activation ??= { background: true });
    clearTimeout(a.timer);
    if (a.configured) a.background = true;
    a.configured = false;
    a.revision = revision;
    a.phase = 'read';
    a.changed = false;
    a.problem = null;
    a.timer = setTimeout(() => {
      const reason =
        a.phase === 'verify' ? (a.problem ?? 'Capacité ASIO non confirmée.') : 'Révision absente de l’état TimoxVasio.';
      this.#cancelActivation(reason);
    }, this.#t.command);
    if (this.#routingSocket?.readyState !== this.#WebSocket.OPEN) {
      this.#cancelActivation('WebSocket TimoxVasio indisponible.');
      return;
    }
    this.#routingSocket.send(
      JSON.stringify({
        ...(this.#manageInputs ? {} : { id: 'scmixer-inputs-' + revision }),
        command: 'client.routing.publish',
        payload: {
          ...this.#routingPayload,
          revision,
          ...(this.#manageInputs && this.#routingPayload.processStart ? { manageInputs: true } : {}),
        },
      }),
    );
    // Le contrôle est déclenché par la publication, sans acquittement.
    if (this.#activation === a) this.#readPublication(a, revision);
  }

  async #readPublication(a, revision) {
    try {
      if (this.#t.publicationDelay) await sleep(this.#t.publicationDelay);
      if (this.#activation !== a || revision !== this.#routingRevision) return;
      a.changed = false;
      a.activity = null;
      const body = await this.#readState();
      if (this.#activation !== a || revision !== this.#routingRevision) return;
      // Sans ordre commun HTTP/WebSocket, un événement pendant le GET invalide la lecture.
      if (a.changed) return this.#readPublication(a, revision);
      a.engine = this.#checkBody(body).state;
      const p = this.#routingPayload;
      const same = (r) =>
        r.clientId === p.clientId &&
        r.processId === p.processId &&
        r.processStart === p.processStart &&
        r.revision === revision;
      const client = body.virtualDrivers
        ?.find((d) => d.id === 'TimoxVasio')
        ?.clients?.find((c) => c.pid === p.processId);
      if (client && p.processStart && client.processStart !== p.processStart)
        return this.#cancelActivation('Instance scsynth remplacée.');
      a.report = body.clientRoutings?.find(same);
      if (!a.report) {
        const refusal = body.clientRoutingErrors?.find(same)?.error;
        if (refusal) {
          const reason = 'Publication TimoxVasio refusée · ' + refusal.code + ' — ' + refusal.message;
          if (!a.background) this.emit('routingError', reason);
          return this.#cancelActivation(reason);
        }
        a.phase = 'waiting';
        return;
      }
      // Une transition audio ne retarde pas la confirmation de la configuration.
      if (
        a.activity &&
        client &&
        (a.activity.state !== client.activity?.state || a.activity.callbackCount > client.activity?.callbackCount)
      )
        client.activity = a.activity;
      a.phase = 'verify';
      a.client = client;
      this.#verify();
    } catch (error) {
      if (this.#activation === a && revision === this.#routingRevision) this.#cancelActivation(error.message);
    }
  }

  #observe(event, data) {
    const a = this.#activation;
    if (!a || !data) return;
    const p = this.#routingPayload;
    if (event === 'clients.activity') {
      const row = data.clients?.find((c) => c.pid === p.processId);
      if (!row?.activity || (row.processStart && row.processStart !== p.processStart)) return;
      if (a.phase === 'read') a.activity = row.activity;
      else if (a.phase === 'verify' && a.client) {
        a.client.activity = row.activity;
        if (a.configured) this.#verifyAudio(a);
      }
      return;
    }
    if (a.phase === 'read') {
      if (['client.routing.changed', 'devices.changed', 'engine.status'].includes(event)) a.changed = true;
      return;
    }
    if (event === 'engine.status' && data.state === 'error')
      return this.#cancelActivation(
        'TimoxVasio en erreur : ' + (data.lastError?.message ?? data.lastError ?? 'cause non renseignée'),
      );
    if (a.phase === 'waiting') {
      if (event === 'client.routing.changed') {
        a.phase = 'read';
        this.#readPublication(a, a.revision);
      }
      return;
    }
    if (event === 'devices.changed') {
      const client = data.virtualDrivers
        ?.find((d) => d.id === 'TimoxVasio')
        ?.clients?.find((c) => c.pid === p.processId);
      if (a.phase === 'attach' && client) {
        if ((this.#manageInputs && !client.processStart) || (p.processStart && client.processStart !== p.processStart))
          return this.#cancelActivation('Instance scsynth remplacée.');
        if (client.processStart) p.processStart = client.processStart;
        a.previous = client.activity?.callbackCount ?? null;
        this.#sendRouting();
        return;
      }
      a.client = client;
    } else if (event === 'engine.status' && data.state) {
      a.engine = data.state;
      if (a.configured && a.phase === 'verify') return this.#verifyAudio(a);
    } else return;
    this.#verify();
  }

  #verify() {
    const a = this.#activation;
    if (a?.phase !== 'verify') return;
    const p = this.#routingPayload;
    const client = a.client;
    if (!client || client.processStart !== p.processStart)
      return this.#cancelActivation('Instance scsynth déconnectée ou remplacée.');
    if (a.engine === 'error') return this.#cancelActivation('TimoxVasio en erreur.');
    const report = a.report;
    const matches = (list, rows, key) =>
      list.length === rows?.length &&
      list.every((x) => rows.some((y) => y.id === x.id && JSON.stringify(y[key]) === JSON.stringify(x[key])));
    const missing = (list, key) => [...new Set(list.flatMap((s) => s[key]))].filter((c) => !client[key]?.includes(c));
    const ins = missing(p.sources, 'inputChannels'),
      outs = missing(p.outputs, 'outputChannels');
    const fits = (rows, key, capacity, closed) =>
      Number.isInteger(capacity) ? rows.every((r) => r[key].every((n) => n <= capacity)) : closed.length === 0;
    const mapped =
      matches(p.sources, report.sources, 'inputChannels') && matches(p.outputs, report.outputs, 'outputChannels');
    // Sur un ancien moteur, un buffer ouvert prouve aussi la capacité du canal.
    const configured =
      mapped &&
      fits(p.sources, 'inputChannels', client.announcedInputChannels, ins) &&
      fits(p.outputs, 'outputChannels', client.announcedOutputChannels, outs);
    if (!configured) {
      a.buffersReady = false;
      this.#routesReady = false;
      a.problem = mapped ? 'Capacité ASIO insuffisante pour les canaux publiés.' : 'Affectations ASIO non confirmées.';
      return;
    }
    const waiting = a.configured;
    if (!waiting) {
      clearTimeout(a.timer);
      a.configured = true;
      a.resolve?.();
    }
    a.buffersReady = !ins.length && !outs.length;
    if (!a.buffersReady && a.engine === 'running' && client.activity?.state === 'running') {
      const problems = [];
      if (ins.length)
        problems.push(
          'entrées ASIO non ouvertes : ' +
            ins.join(', ') +
            '. Entrées annoncées par TimoxVasio : ' +
            client.announcedInputChannels,
        );
      if (outs.length) problems.push('sorties ASIO non ouvertes : ' + outs.join(', '));
      const reason = 'scsynth PID ' + p.processId + ' · ' + problems.join(' · ');
      if (a.problem !== reason) this.emit('routingError', reason);
      a.problem = reason;
    } else a.problem = null;
    this.#verifyAudio(a, waiting || a.background);
  }

  #verifyAudio(a, notify = true) {
    const activity = a.client.activity;
    const count = activity?.callbackCount;
    const flowing = Number.isInteger(count) && Number.isInteger(a.previous) && count > a.previous;
    a.previous = count;
    if (!a.buffersReady || activity?.state !== 'running' || a.engine !== 'running') {
      this.#routesReady = false;
      return;
    }
    if (!flowing || this.#routesReady) return;
    this.#routesReady = true;
    if (notify) this.emit('routingActive');
  }

  /** @returns {Promise<object>} corps de /api/v1/state, ou { unreachable } si aucune réponse. */
  async #readState() {
    const url = `${this.#url}/api/v1/state`;
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), this.#t.read);
    try {
      let res;
      try {
        res = await this.#fetch(url, { signal: controller.signal });
      } catch (e) {
        return { unreachable: `${e?.cause?.code ?? e?.message ?? e}` };
      }
      if (!res.ok) throw notReady(`TimoxVasio a répondu HTTP ${res.status} (${url}).`);
      try {
        return await res.json();
      } catch (e) {
        throw notReady(`Réponse de TimoxVasio illisible (${url}) : ${e?.message ?? e}.`);
      }
    } finally {
      clearTimeout(timer);
    }
  }

  #checkBody(body) {
    if (body?.apiVersion !== TIMOXVASIO_API_VERSION) {
      throw notReady(
        `Version d'API TimoxVasio non prise en charge : apiVersion « ${body?.apiVersion} » (attendue « ${TIMOXVASIO_API_VERSION} »).`,
      );
    }
    if (body.engine === null || typeof body.engine !== 'object')
      throw notReady('Réponse de TimoxVasio sans champ engine.');
    return body.engine;
  }

  async #hostProcesses() {
    try {
      return await this.#listHost();
    } catch (e) {
      throw notReady(
        `Inventaire des processus impossible (${e?.message ?? e}) ; présence de l'hôte TimoxVasio indéterminée, aucun lancement.`,
      );
    }
  }

  /** Lance l'hôte TimoxVasio et renvoie { port, pid, command } d'après l'événement JSON `api.ready`. */
  async #launchHost() {
    if (!this.#exists(this.#exe)) {
      throw notReady(
        `Hôte TimoxVasio introuvable : ${this.#exe} (SCMIXER_TIMOXVASIO_ENGINE_EXE). Installer Timox VASIO ou démarrer l'hôte.`,
      );
    }
    const child = this.#spawn(this.#exe, [], {
      cwd: path.win32.dirname(this.#exe),
      stdio: ['ignore', 'pipe', 'pipe'],
      windowsHide: true,
      detached: true,
    });
    const pid = child.pid;
    const port = await new Promise((resolve, reject) => {
      let out = '';
      let err = '';
      let done = false;
      let timer = null;
      const finish = (fn, value) => {
        if (done) return;
        done = true;
        clearTimeout(timer);
        fn(value);
      };
      timer = setTimeout(() => {
        try {
          child.kill();
        } catch {
          /* déjà terminé */
        }
        finish(
          reject,
          notReady(
            `Événement api.ready non reçu en ${this.#t.ready} ms de l'hôte TimoxVasio lancé (PID ${pid}) ; ce processus lancé par le moteur est arrêté.${err ? ` stderr : ${err.trim()}` : ''}`,
          ),
        );
      }, this.#t.ready);
      child.once('error', (e) =>
        finish(reject, notReady(`Lancement de l'hôte TimoxVasio impossible : ${e?.message ?? e}.`)),
      );
      child.once('exit', (code) =>
        finish(
          reject,
          notReady(
            `L'hôte TimoxVasio s'est arrêté (code ${code}) avant api.ready.${err ? ` stderr : ${err.trim()}` : ''}`,
          ),
        ),
      );
      child.stderr?.on('data', (d) => {
        err = (err + d).slice(-2000);
      });
      child.stdout?.on('data', (d) => {
        out += d;
        let nl;
        while ((nl = out.indexOf('\n')) >= 0) {
          const line = out.slice(0, nl).trim();
          out = out.slice(nl + 1);
          let msg;
          try {
            msg = JSON.parse(line);
          } catch {
            continue;
          }
          if (msg?.event === 'api.ready') {
            if (!Number.isInteger(msg.port) || msg.port < 1 || msg.port > 65535) {
              finish(reject, notReady(`Événement api.ready de TimoxVasio sans port valide : ${line}.`));
            } else {
              finish(resolve, msg.port);
            }
          }
        }
      });
    });
    // L'hôte reste disponible pour les autres clients : le moteur ne le retient pas.
    child.stdout?.removeAllListeners?.('data');
    child.stderr?.removeAllListeners?.('data');
    child.stdout?.resume?.();
    child.stderr?.resume?.();
    child.stdout?.unref?.();
    child.stderr?.unref?.();
    child.unref?.();
    const command = `"${this.#exe}"`;
    this.#registry?.add({ role: HOST_ROLE, pid, command, ownedByEngine: true });
    return { port, pid, command };
  }

  /** engine.start sur le WebSocket vasio.api.v1 ; attend l'acquittement portant le même identifiant. */
  async #sendEngineStart() {
    const reply = await this.#command('engine.start');
    if (reply.success === true) return reply.result;
    throw notReady(
      `TimoxVasio a refusé engine.start : ${reply.error?.code ?? 'erreur'} — ${reply.error?.message ?? 'sans message'}.`,
    );
  }

  /**
   * Commande ponctuelle sur une connexion WebSocket vasio.api.v1 dédiée ; renvoie la réponse portant le même
   * identifiant ({ success, result | error }). Une connexion ou un délai en échec lève TIMOXVASIO_NOT_READY.
   */
  #command(command, payload) {
    const wsUrl = `${this.#url.replace(/^http/, 'ws')}/api/v1/ws`;
    const id = `mx-${command}-${Date.now()}-${++this.#commandSeq}`;
    return new Promise((resolve, reject) => {
      let ws;
      let done = false;
      let timer = null;
      const finish = (fn, value) => {
        if (done) return;
        done = true;
        clearTimeout(timer);
        try {
          ws?.close();
        } catch {
          /* fermeture best effort */
        }
        fn(value);
      };
      timer = setTimeout(
        () => finish(reject, notReady(`TimoxVasio n'a pas acquitté ${command} en ${this.#t.command} ms.`)),
        this.#t.command,
      );
      try {
        ws = new this.#WebSocket(wsUrl, 'vasio.api.v1');
      } catch (e) {
        finish(reject, notReady(`Connexion WebSocket TimoxVasio impossible (${wsUrl}) : ${e?.message ?? e}.`));
        return;
      }
      ws.on('open', () => ws.send(JSON.stringify({ id, command, ...(payload !== undefined && { payload }) })));
      ws.on('error', (e) =>
        finish(reject, notReady(`WebSocket TimoxVasio en erreur (${wsUrl}) : ${e?.message ?? e}.`)),
      );
      ws.on('close', () => finish(reject, notReady(`WebSocket TimoxVasio fermé avant l'acquittement de ${command}.`)));
      ws.on('message', (data) => {
        let msg;
        try {
          msg = JSON.parse(String(data));
        } catch {
          return;
        }
        if (msg?.id === id) finish(resolve, msg); // les événements (engine.status…) sont ignorés
      });
    });
  }

  async #waitState(predicate, timeoutMs) {
    const deadline = Date.now() + timeoutMs;
    for (;;) {
      const body = await this.#readState();
      if (body.unreachable) throw notReady(`TimoxVasio est devenu injoignable (${this.#url}) : ${body.unreachable}.`);
      const engine = this.#checkBody(body);
      if (predicate(engine) || Date.now() >= deadline) return body;
      await sleep(this.#t.poll);
    }
  }

  /**
   * Prépare l'horloge du pilote pour que scsynth puisse s'attacher à TimoxVasio.
   * @returns {Promise<{ audioClock: { sampleRate: number, bufferFrames: number },
   *   info: { apiUrl: string, apiVersion: string, hostPid: number|null, launchedByEngine: boolean, physicalDriverId: string|null, state: string } }>}
   */
  async prepare() {
    let hostPid = null;
    let launched = false;
    let body = await this.#readState();
    if (body.unreachable) {
      const reason = body.unreachable;
      const existing = await this.#hostProcesses();
      if (existing.length > 0) {
        const pids = existing.map((p) => p.pid).join(', ');
        throw notReady(
          `Un hôte TimoxVasio est actif (PID ${pids}) mais son API est injoignable sur ${this.#url} (${reason}) ; aucun second hôte n'est lancé et le processus existant n'est pas touché. Vérifier SCMIXER_TIMOXVASIO_URL ou l'état de l'hôte.`,
        );
      }
      const host = await this.#launchHost();
      this.#url = `http://127.0.0.1:${host.port}`;
      hostPid = host.pid;
      launched = true;
      body = await this.#readState();
      if (body.unreachable)
        throw notReady(
          `Hôte TimoxVasio lancé (PID ${host.pid}) mais son API est injoignable sur ${this.#url} : ${body.unreachable}.`,
        );
    } else {
      const existing = await this.#hostProcesses().catch(() => []);
      const live = existing[0] ?? null;
      hostPid = live?.pid ?? null;
      const owned = this.#registry
        ?.entries()
        .find((e) => e.role === HOST_ROLE && e.ownedByEngine === true && e.pid === hostPid);
      launched = Boolean(owned && live && normCommand(owned.command) === normCommand(live.command));
      // Entrées périmées : un hôte inscrit mais disparu n'est plus suivi.
      for (const e of this.#registry?.entries() ?? []) {
        if (e.role === HOST_ROLE && !existing.some((p) => p.pid === e.pid)) this.#registry.remove(e.pid);
      }
    }
    let engine = this.#checkBody(body);

    if (engine.state === 'reconfiguring') {
      body = await this.#waitState((e) => e.state !== 'reconfiguring', this.#t.reconfiguring);
      engine = this.#checkBody(body);
    }
    if (engine.state === 'error') {
      throw notReady(`TimoxVasio est en erreur : ${engine.lastError ?? 'cause non renseignée'}.`);
    }
    if (engine.state === 'stopped') {
      if (!engine.physicalDriverId) {
        throw notReady(
          'aucun pilote physique configuré dans TimoxVasio — choisissez le périphérique maître dans Timox VASIO Control',
        );
      }
      await this.#sendEngineStart();
      body = await this.#waitState(
        (e) =>
          e.state === 'running' ||
          e.state === 'error' ||
          (e.state === 'stopped' && positiveInt(e.sampleRate) && positiveInt(e.bufferFrames)),
        this.#t.running,
      );
      engine = this.#checkBody(body);
      if (engine.state === 'error')
        throw notReady(`TimoxVasio est en erreur après engine.start : ${engine.lastError ?? 'cause non renseignée'}.`);
    }
    if (engine.state !== 'running' && engine.state !== 'stopped' && engine.state !== 'idle') {
      throw notReady(`TimoxVasio n'est pas prêt : état « ${engine.state} ».`);
    }
    if (!positiveInt(engine.sampleRate)) {
      throw notReady(
        `TimoxVasio n'a pas de fréquence d'échantillonnage valide : sampleRate ${JSON.stringify(engine.sampleRate)}.`,
      );
    }
    if (!positiveInt(engine.bufferFrames)) {
      throw notReady(
        `TimoxVasio n'a pas de taille de tampon valide : bufferFrames ${JSON.stringify(engine.bufferFrames)}.`,
      );
    }
    this.#inputDevice = describeDevice(body);
    return {
      audioClock: { sampleRate: engine.sampleRate, bufferFrames: engine.bufferFrames },
      info: {
        apiUrl: this.#url,
        apiVersion: body.apiVersion,
        hostPid,
        launchedByEngine: launched,
        physicalDriverId: engine.physicalDriverId ?? null,
        state: engine.state,
      },
    };
  }
}
