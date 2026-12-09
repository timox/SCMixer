import fs from 'node:fs';
import path from 'node:path';
import { spawn } from 'node:child_process';
import { EventEmitter } from 'node:events';
import WebSocket from 'ws';
import { ApiError } from '../contract/errors.js';
import { listProcessesWindows } from './process-registry.js';
import { describeSources } from '../session/source-inputs.js';

/** Version de l'API TimoxVasio visée (GET /api/v1/state, champ apiVersion). Aucune autre version n'est acceptée. */
export const TIMOXVASIO_API_VERSION = '1.1';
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
      gain: 1,
      mute: false,
    })),
  );
}

function describeDevice(body, scsynthPid) {
  const driver = body?.virtualDrivers?.find((d) => d.id === 'TimoxVasio');
  const configured = new Map();
  for (const route of body?.configuredRoutes ?? []) {
    const to = /^virtual:TimoxVasio:(app:scsynth\.exe|\d+):input:(\d+)$/i.exec(route.destinationEndpointId);
    if (!to || (/^\d+$/.test(to[1]) && Number(to[1]) !== scsynthPid)) continue;
    const from = /^virtual:TimoxVasio:(?:app:(.+)|(\d+)):output:\d+$/i.exec(route.sourceEndpointId);
    if (!from) continue;
    const name = (from[1] || driver?.clients?.find((c) => c.pid === Number(from[2]))?.processName)?.replace(
      /\.exe$/i,
      '',
    );
    if (!name) continue;
    if (!configured.has(to[2])) configured.set(to[2], new Set());
    configured.get(to[2]).add(name);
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
 * Forme comparable d'une extrémité TimoxVasio : l'identifiant d'un client présent (PID) et son identifiant stable
 * (app:<exécutable>) désignent le même port.
 */
function endpointKey(id, clients) {
  const pid = /^virtual:TimoxVasio:(\d+):(input|output):(\d+)$/i.exec(id);
  if (pid) {
    const client = clients.find((c) => c.pid === Number(pid[1]));
    if (client) return `app:${client.processName.toLowerCase()}:${pid[2]}:${pid[3]}`;
  }
  const app = /^virtual:TimoxVasio:app:(.+):(input|output):(\d+)$/i.exec(id);
  return app ? `app:${app[1].toLowerCase()}:${app[2]}:${app[3]}` : id;
}

/**
 * Routes que SCMixer possède dans la configuration TimoxVasio :
 *  - sorties Master et Cue de scsynth vers la paire physique choisie (OUTPUT_ROUTE_PREFIX) ;
 *  - sorties d'une application vers les entrées de scsynth d'une source alimentée (FEED_ROUTE_PREFIX).
 * Les routes des autres applications sont conservées telles quelles. Une application absente garde la route déjà
 * enregistrée (TimoxVasio la réactive à son retour) ; sans route enregistrée, la source attend (« waiting »).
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
      const client = clients.find((c) => String(c.processName).toLowerCase() === input.feed.application.toLowerCase());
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
      // Application absente : la route enregistrée (identifiant stable) est gardée si elle vise encore ce canal.
      const stored = ids.map((id, i) =>
        ours.find(
          (r) =>
            r.id === id &&
            endpointKey(r.sourceEndpointId, clients) ===
              `app:${input.feed.application.toLowerCase()}:output:${input.feed.channel + i}` &&
            endpointKey(r.destinationEndpointId, clients) === `app:scsynth.exe:input:${input.first + i}`,
        ),
      );
      if (stored.every(Boolean)) {
        status.feeds[input.id] = 'routed';
        wanted.push(...stored);
      } else status.feeds[input.id] = 'waiting';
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
 *  2. apiVersion exactement « 1.1 » ;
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
  #routingRevision = 0;
  #routingWaiter = null;
  #routingPending = new Map();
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

  async publishInputs(session, processId) {
    if (!positiveInt(processId)) throw notReady('PID scsynth invalide pour déclarer ses entrées TimoxVasio.');
    const sources = reportedInputs(session, this.#inputDevice);
    if (sources.length === 0) {
      this.clearRouting();
      return;
    }
    const payload = {
      clientId: 'scmixer',
      processId,
      processName: 'scsynth.exe',
      sources,
      outputs: ['master', 'cue'].map((id) => ({
        id,
        name: id === 'master' ? 'Master' : 'Cue',
        outputChannels: [session.outputChannels[id], session.outputChannels[id] + 1],
        gain: 1,
      })),
      routes: [],
    };
    this.#rejectRoutingWaiters(new Error('Déclaration remplacée par une configuration plus récente.'));
    this.#routingPayload = payload;
    await this.#waitForInputs(payload);
  }

  /**
   * Déclare à TimoxVasio le nombre de canaux ASIO de scsynth (profil d'application de scsynth.exe), avant son
   * lancement : TimoxVasio n'en alloue pas davantage. Les profils des autres applications sont renvoyés tels quels
   * (PUT remplace la liste entière) ; rien n'est envoyé si le profil est déjà à jour.
   */
  async declareScsynthChannels(inputChannels, outputChannels) {
    const url = `${this.#url}/api/v1/application-profiles`;
    const call = async (init) => {
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), this.#t.read);
      try {
        const res = await this.#fetch(url, { ...init, signal: controller.signal });
        if (!res.ok) throw notReady(`TimoxVasio a répondu HTTP ${res.status} (${url}).`);
        return await res.json();
      } catch (e) {
        if (e instanceof ApiError) throw e;
        throw notReady(`Profils d'application TimoxVasio illisibles (${url}) : ${e?.cause?.code ?? e?.message ?? e}.`);
      } finally {
        clearTimeout(timer);
      }
    };
    const current = (await call({ method: 'GET' }))?.profiles ?? [];
    const own = current.find((p) => /^scsynth\.exe$/i.test(p.processName));
    if (own?.inputChannels === inputChannels && own?.outputChannels === outputChannels) return false;
    const profiles = [
      ...current
        .filter((p) => p !== own)
        .map(({ processName, inputChannels: i, outputChannels: o }) => ({
          processName,
          inputChannels: i,
          outputChannels: o,
        })),
      { processName: 'scsynth.exe', inputChannels, outputChannels },
    ];
    await call({ method: 'PUT', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ profiles }) });
    return true;
  }

  /** Applications clientes de TimoxVasio pouvant alimenter une source (lecture de GET /api/v1/state). */
  async applications() {
    const body = await this.#readState();
    if (body.unreachable) throw notReady(`TimoxVasio injoignable (${this.#url}) : ${body.unreachable}.`);
    this.#checkBody(body);
    return feedingApplications(body);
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
      const engine = this.#checkBody(body);
      const plan = plannedRoutes(body, session, processId);
      if (!plan.changed) return plan.status;
      const reply = await this.#command('configuration.apply', {
        physicalDriverId: engine.physicalDriverId,
        sampleRate: engine.sampleRate,
        bufferFrames: engine.bufferFrames,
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
    this.#routingPayload = null;
    clearTimeout(this.#routingReconnect);
    this.#routingReconnect = null;
    this.#rejectRoutingWaiters(new Error('Déclaration des entrées TimoxVasio annulée.'));
    this.#routingSocket?.close();
    this.#routingSocket = null;
  }

  #rejectRoutingWaiters(error) {
    if (this.#routingWaiter) {
      clearTimeout(this.#routingWaiter.timer);
      this.#routingWaiter.reject(error);
      this.#routingWaiter = null;
    }
    for (const [id, pending] of this.#routingPending) {
      clearTimeout(pending.timer);
      pending.reject(error);
      this.#routingPending.delete(id);
    }
  }

  #connectRouting() {
    if (this.#routingSocket || !this.#routingPayload) return;
    const url = `${this.#url.replace(/^http/, 'ws')}/api/v1/ws`;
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
      if (this.#routingWaiter) {
        const waiter = this.#routingWaiter;
        this.#routingWaiter = null;
        this.#sendRouting(waiter);
      } else this.#sendRouting();
    });
    socket.on('message', (data) => {
      let message;
      try {
        message = JSON.parse(String(data));
      } catch {
        return;
      }
      const pending = this.#routingPending.get(message.id);
      if (!pending) return;
      clearTimeout(pending.timer);
      this.#routingPending.delete(message.id);
      if (message.success === true) pending.resolve();
      else {
        const error = new Error(
          `Déclaration des entrées TimoxVasio refusée : ${message.error?.code ?? 'erreur'} — ${message.error?.message ?? 'sans message'}`,
        );
        pending.reject(error);
        this.emit('routingError', error.message);
      }
    });
    socket.on('error', (error) => this.emit('routingError', `WebSocket de routage TimoxVasio : ${error.message}`));
    socket.on('close', () => {
      if (this.#routingSocket !== socket) return;
      this.#routingSocket = null;
      this.#rejectRoutingWaiters(new Error('WebSocket TimoxVasio fermé avant confirmation des entrées.'));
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

  #sendRouting(waiter = null) {
    if (!this.#routingPayload || this.#routingSocket?.readyState !== this.#WebSocket.OPEN) {
      if (waiter) waiter.reject(new Error('WebSocket TimoxVasio indisponible pour déclarer les entrées.'));
      return;
    }
    const revision = ++this.#routingRevision;
    const id = `scmixer-inputs-${revision}`;
    if (waiter) {
      clearTimeout(waiter.timer);
      waiter.timer = setTimeout(() => {
        this.#routingPending.delete(id);
        waiter.reject(new Error(`TimoxVasio n'a pas acquitté la déclaration des entrées en ${this.#t.command} ms.`));
      }, this.#t.command);
      this.#routingPending.set(id, waiter);
    }
    this.#routingSocket.send(
      JSON.stringify({
        id,
        command: 'client.routing.publish',
        payload: { ...this.#routingPayload, revision },
      }),
    );
  }

  #publishRoutingAndWait() {
    return new Promise((resolve, reject) => {
      const waiter = {
        resolve,
        reject,
        timer: setTimeout(() => {
          if (this.#routingWaiter === waiter) this.#routingWaiter = null;
          reject(new Error(`WebSocket TimoxVasio non prêt pour déclarer les entrées en ${this.#t.command} ms.`));
        }, this.#t.command),
      };
      if (this.#routingSocket?.readyState === this.#WebSocket.OPEN) this.#sendRouting(waiter);
      else this.#routingWaiter = waiter;
    });
  }

  async #waitForInputs(payload) {
    const { processId } = payload;
    const expected = [...new Set(payload.sources.flatMap((source) => source.inputChannels))];
    let published = false;
    let previousCallbacks = null;
    let lastProblem = null;
    while (this.#routingPayload === payload) {
      let body;
      try {
        body = await this.#readState();
      } catch (error) {
        if (this.#routingPayload !== payload) break;
        if (lastProblem !== error.message)
          this.emit('routingError', `Activation TimoxVasio toujours attendue : ${error.message}`);
        lastProblem = error.message;
        await sleep(this.#t.poll);
        continue;
      }
      if (this.#routingPayload !== payload) break;
      if (this.#routingPayload !== payload) break;
      if (body.unreachable) {
        if (lastProblem !== body.unreachable)
          this.emit('routingError', `Activation TimoxVasio toujours attendue : API injoignable (${body.unreachable}).`);
        lastProblem = body.unreachable;
        await sleep(this.#t.poll);
        continue;
      }
      lastProblem = null;
      const engine = this.#checkBody(body);
      if (engine.state === 'error') {
        throw notReady(`TimoxVasio est en erreur : ${engine.lastError ?? 'cause non renseignée'}.`);
      }
      const client = body.virtualDrivers
        ?.find((driver) => driver.id === 'TimoxVasio')
        ?.clients?.find((entry) => entry.pid === processId);
      if (!published && client) {
        this.#connectRouting();
        await this.#publishRoutingAndWait();
        published = true;
        continue;
      }
      const report = body.clientRoutings?.find(
        (entry) => entry.clientId === 'scmixer' && entry.processId === processId,
      );
      const reported = new Set(report?.sources?.flatMap((source) => source.inputChannels) ?? []);
      const allocated = new Set(client?.inputChannels ?? []);
      const callbacks = client?.activity?.callbackCount;
      const flowing =
        client?.activity?.state === 'running' &&
        Number.isInteger(callbacks) &&
        previousCallbacks !== null &&
        callbacks > previousCallbacks;
      if (
        published &&
        engine.state === 'running' &&
        expected.every((channel) => reported.has(channel) && allocated.has(channel)) &&
        flowing
      )
        return;
      previousCallbacks = callbacks ?? null;
      await sleep(this.#t.poll);
    }
    throw notReady('Attente de l’activation TimoxVasio annulée.');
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
    if (engine.state !== 'running' && engine.state !== 'stopped') {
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
