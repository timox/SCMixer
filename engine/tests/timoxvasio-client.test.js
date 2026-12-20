import test from 'node:test';
import assert from 'node:assert/strict';
import { EventEmitter } from 'node:events';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {
  TimoxVasioClient,
  timoxRoutingPayload,
  feedingApplications,
  physicalOutputPairs,
  plannedRoutes,
} from '../src/runtime/timoxvasio-client.js';
import { ProcessRegistry } from '../src/runtime/process-registry.js';

const EXE = 'C:\\Program Files\\TimoxVasio\\resources\\backend\\TimoxVirtualAsioEngine.exe';
const body = (engine = {}, apiVersion = '2.0') => ({
  apiVersion,
  engine: {
    state: 'running',
    physicalDriverId: 'drv',
    sampleRate: 48000,
    bufferFrames: 2048,
    lastError: null,
    ...engine,
  },
});
const notReady = (re) => (e) => e.code === 'TIMOXVASIO_NOT_READY' && e.status === 409 && re.test(e.message);

/** Hôte simulé : état modifiable, joignable ou non selon l'URL. */
function world({ reachable = () => true, state = body(), hosts = [], startFlipsTo = 'running' } = {}) {
  const w = {
    reachable,
    state,
    hosts,
    urls: [],
    spawns: [],
    wsCommands: [],
    wsUrls: [],
    killed: [],
    fetchImpl: async (url, opts) => {
      assert.ok(opts.signal);
      w.urls.push(url);
      if (!w.reachable(url)) throw Object.assign(new TypeError('fetch failed'), { cause: { code: 'ECONNREFUSED' } });
      return { ok: true, status: 200, json: async () => structuredClone(w.state) };
    },
    WebSocketImpl: class extends EventEmitter {
      static OPEN = 1;
      readyState = 0;

      constructor(url, protocol) {
        super();
        w.wsUrls.push([url, protocol]);
        w.socket = this;
        setImmediate(() => {
          this.readyState = this.constructor.OPEN;
          this.emit('open');
        });
      }
      send(text) {
        const msg = JSON.parse(text);
        w.wsCommands.push(msg);
        if (msg.command === 'client.routing.publish' && !w.wsFail) return;
        setImmediate(() => {
          this.emit('message', Buffer.from(JSON.stringify({ event: 'engine.status', payload: {} })));
          if (w.wsFail) {
            this.emit(
              'message',
              Buffer.from(
                JSON.stringify({
                  id: msg.id,
                  success: false,
                  error: { code: w.failureCode || 'AUDIO_ENGINE_UNAVAILABLE', message: 'indisponible' },
                }),
              ),
            );
            return;
          }
          if (startFlipsTo) w.state = body({ state: startFlipsTo });
          this.emit(
            'message',
            Buffer.from(
              JSON.stringify({
                id: msg.id,
                success: true,
                result: {
                  accepted: true,
                  ...(msg.command === 'client.routing.prepare' ? { ...msg.payload, manageInputs: w.manageInputs } : {}),
                },
              }),
            ),
          );
        });
      }
      close() {}
    },
    listHostProcesses: async () => w.hosts,
    existsImpl: () => true,
    spawnImpl: (exe, args, opts) => {
      const child = new EventEmitter();
      child.pid = 9100;
      child.stdout = new EventEmitter();
      child.stderr = new EventEmitter();
      child.kill = () => {
        w.killed.push(child.pid);
      };
      child.unref = () => {};
      w.spawns.push({ exe, args, opts, child });
      if (w.apiReadyPort)
        setImmediate(() => child.stdout.emit('data', Buffer.from(`{"event":"api.ready","port":${w.apiReadyPort}}\n`)));
      return child;
    },
  };
  return w;
}

const mk = (w, extra = {}) =>
  new TimoxVasioClient({
    apiUrl: 'http://127.0.0.1:52525/',
    fetchImpl: w.fetchImpl,
    WebSocketImpl: w.WebSocketImpl,
    spawnImpl: w.spawnImpl,
    listHostProcesses: w.listHostProcesses,
    engineExe: EXE,
    existsImpl: w.existsImpl,
    timeouts: { publicationDelay: 0, read: 50, ready: 60, command: 200, running: 150, reconfiguring: 100, poll: 5 },
    ...extra,
  });
const tmpRegistry = () =>
  new ProcessRegistry({ dataDir: fs.mkdtempSync(path.join(os.tmpdir(), 'mx-tv-')), listProcesses: async () => [] });

test(
  'publication des entrées : attend les canaux alloués et des callbacks actifs après envoi',
  { timeout: 2000 },
  async () => {
    const w = world({ startFlipsTo: null });
    const client = {
      pid: 42,
      processStart: '777',
      inputChannels: [13, 14],
      outputChannels: [1, 2],
      announcedInputChannels: 16,
      announcedOutputChannels: 8,
      activity: { state: 'running', callbackCount: 1 },
    };
    const devices = { virtualDrivers: [{ id: 'TimoxVasio', clients: [client] }] };
    let reads = 0;
    const mixer = mk(w, {
      fetchImpl: async () => {
        ++reads;
        const reports = w.wsCommands.map((c) => c.payload);
        return { ok: true, json: async () => structuredClone({ ...body(), clientRoutings: reports, ...devices }) };
      },
    });
    const notify = (event, payload) => w.socket.emit('message', Buffer.from(JSON.stringify({ event, payload })));
    const activity = () => notify('clients.activity', { clients: [{ pid: 42, activity: client.activity }] });
    const diagnostics = [];
    mixer.on('routingError', (message) => diagnostics.push(message));
    try {
      const sources = [
        {
          id: 'src-1',
          name: 'Renoise',
          firstChannel: 13,
          width: 4,
          inputs: [
            { id: 'src-1.in1', first: 13, width: 2, name: 'Batterie' },
            { id: 'src-1.in2', first: 9, width: 2 },
          ],
        },
        { id: 'src-2', name: 'Enregistreur', firstChannel: 13, width: 2 },
      ];
      const session = { sources, outputChannels: { master: 5, cue: 1 } };
      const pending = mixer.publishInputs(session, 42);
      await new Promise(setImmediate);
      await new Promise(setImmediate);
      assert.equal(reads, 2);
      await pending;
      assert.equal(mixer.routesReady, false);
      assert.equal(diagnostics.length, 1);
      assert.match(diagnostics[0], /PID 42 .*non ouvertes : 9, 10.*TimoxVasio : 16/);
      assert.match(diagnostics[0], /sorties ASIO non ouvertes : 5, 6/);
      client.inputChannels = [9, 10, 13, 14];
      client.activity.callbackCount++;
      notify('devices.changed', devices);
      assert.match(diagnostics.at(-1), /sorties ASIO non ouvertes/);
      client.outputChannels = [1, 2, 5, 6];
      notify('devices.changed', devices);
      client.activity.callbackCount++;
      activity();
      assert.equal(mixer.routesReady, true);
      assert.equal(reads, 2);
      assert.equal(w.wsCommands[0].command, 'client.routing.publish');
      assert.equal(w.wsCommands[0].payload.processStart, '777');
      assert.deepEqual(
        w.wsCommands[0].payload.sources.map((s) => [s.id, s.name, s.inputChannels]),
        [
          ['src-1.in1', 'Renoise · Batterie', [13, 14]],
          ['src-1.in2', 'Renoise · Entrées 9–10', [9, 10]],
          ['src-2.in1', 'Enregistreur', [13, 14]],
        ],
      );
      assert.deepEqual(
        w.wsCommands[0].payload.outputs.map((output) => output.outputChannels),
        [
          [5, 6],
          [1, 2],
        ],
      );
      assert.equal(w.wsCommands[0].payload.routes.length, 6);
      sources[1].inputs = [{ id: 'src-2.in1', first: 13, width: 2, name: 'Retour' }];
      sources[0].inputs[0].name = 'Basse';
      const second = mixer.publishInputs(session, 42);
      await new Promise(setImmediate);
      await new Promise(setImmediate);
      let done = false;
      second.then(() => {
        done = true;
      });
      notify('client.routing.changed', { clientRoutings: [w.wsCommands[0].payload] });
      client.activity.callbackCount++;
      activity();
      await new Promise(setImmediate);
      assert.equal(done, true); // La révision périmée ne remplace pas le GET plus récent.
      notify('client.routing.changed', { clientRoutings: [w.wsCommands[1].payload] });
      client.activity.callbackCount++;
      activity();
      await second;
      assert.equal(w.wsCommands[1].payload.sources[0].id, 'src-1.in1');
      assert.equal(w.wsCommands[1].payload.sources[0].name, 'Renoise · Basse');
      assert.equal(w.wsCommands[1].payload.sources[2].name, 'Enregistreur · Retour');
      assert.equal(w.wsCommands[1].payload.revision, w.wsCommands[0].payload.revision + 1);
    } finally {
      mixer.clearRouting();
    }
  },
);

test('publication des entrées : clearRouting interrompt la vérification après envoi', { timeout: 2000 }, async () => {
  const w = world({ startFlipsTo: null });
  let polled;
  const firstPoll = new Promise((resolve) => {
    polled = resolve;
  });
  const mixer = mk(w, {
    fetchImpl: async () => {
      if (w.wsCommands.length) polled();
      return {
        ok: true,
        json: async () => ({
          ...body(),
          virtualDrivers: [{ id: 'TimoxVasio', clients: [{ pid: 42 }] }],
        }),
      };
    },
  });
  const publishing = mixer.publishInputs(
    { sources: [{ id: 'src-1', firstChannel: 1, width: 1 }], outputChannels: { master: 1, cue: 3 } },
    42,
  );
  const cancelled = assert.rejects(publishing, notReady(/annulée/));
  await firstPoll;
  mixer.clearRouting();
  await cancelled;
});

test('hôte présent et running : horloge et informations, aucune commande, aucun lancement', async () => {
  const w = world({ hosts: [{ pid: 4242, name: 'TimoxVirtualAsioEngine.exe', command: `"${EXE}"` }] });
  const res = await mk(w).prepare();
  assert.deepEqual(res.audioClock, { sampleRate: 48000, bufferFrames: 2048 });
  assert.deepEqual(res.info, {
    apiUrl: 'http://127.0.0.1:52525',
    apiVersion: '2.0',
    hostPid: 4242,
    launchedByEngine: false,
    physicalDriverId: 'drv',
    state: 'running',
  });
  assert.deepEqual(w.urls, ['http://127.0.0.1:52525/api/v1/state']);
  assert.equal(w.spawns.length, 0);
  assert.equal(w.wsCommands.length, 0);
});

test('paires : capacité et applications proviennent des routes configurées du client scsynth', async () => {
  const route = (app, target, ch) => ({
    sourceEndpointId: 'virtual:TimoxVasio:' + app + ':output:1',
    destinationEndpointId: 'virtual:TimoxVasio:' + target + ':input:' + ch,
  });
  const w = world({
    state: {
      ...body(),
      virtualDrivers: [
        {
          id: 'TimoxVasio',
          channelsPerDirection: 32,
          clients: [
            { pid: 12, processName: 'Renoise.exe', processStart: '11' },
            { pid: 13, processName: 'mixxx.exe', processStart: '22' },
            { pid: 42, processName: 'scsynth.exe', processStart: '33' },
          ],
        },
      ],
      configuredRoutes: [
        route('12', '42', 9),
        route('13@22', '42@33', 13),
        route('app:Autre.exe', '85', 9),
        route('13@22', '42@33', 6),
        route('12', '42', 6),
      ],
    },
  });
  const mixer = mk(w);
  assert.deepEqual(await mixer.inputDevice(42), {
    inputChannelCount: 32,
    pairAlignment: 'any',
    applicationByChannel: { 9: 'Renoise', 13: 'mixxx' },
  });
  w.reachable = () => false;
  assert.equal((await mixer.inputDevice(42)).inputChannelCount, null);
});

test('refus INVALID_CLIENT_ROUTING journalisé et transmis au demandeur', async () => {
  const w = world({ state: { ...body(), virtualDrivers: [{ id: 'TimoxVasio', clients: [{ pid: 42 }] }] } });
  w.wsFail = true;
  w.failureCode = 'INVALID_CLIENT_ROUTING';
  const mixer = mk(w);
  const errors = [];
  mixer.on('routingError', (msg) => errors.push(msg));
  try {
    await assert.rejects(
      mixer.publishInputs(
        { sources: [{ id: 'src-2', firstChannel: 3, width: 2 }], outputChannels: { master: 1, cue: 3 } },
        42,
      ),
      /INVALID_CLIENT_ROUTING/,
    );
    assert.match(errors[0], /INVALID_CLIENT_ROUTING/);
  } finally {
    mixer.clearRouting();
  }
});

test('API 2.0 exigée, API 1.0 et 1.1 refusées', async () => {
  await assert.rejects(mk(world({ state: body({}, '1.0') })).prepare(), notReady(/apiVersion « 1\.0 ».*« 2\.0 »/));
  await assert.rejects(mk(world({ state: body({}, '1.1') })).prepare(), notReady(/apiVersion/));
  await assert.rejects(mk(world({ state: { apiVersion: '2.0' } })).prepare(), notReady(/engine/));
});

test('hôte absent : lancé sans argument, port lu dans api.ready, enregistré, API relue sur ce port', async () => {
  const registry = tmpRegistry();
  const w = world({ reachable: (url) => url.includes(':53001'), hosts: [] });
  w.apiReadyPort = 53001;
  const res = await mk(w, { registry }).prepare();
  assert.equal(w.spawns.length, 1);
  assert.equal(w.spawns[0].exe, EXE);
  assert.deepEqual(w.spawns[0].args, []);
  assert.equal(w.spawns[0].opts.cwd, 'C:\\Program Files\\TimoxVasio\\resources\\backend');
  assert.deepEqual(w.spawns[0].opts.stdio, ['ignore', 'pipe', 'pipe']);
  assert.equal(res.info.apiUrl, 'http://127.0.0.1:53001');
  assert.equal(res.info.hostPid, 9100);
  assert.equal(res.info.launchedByEngine, true);
  const [entry] = registry.entries();
  assert.equal(entry.role, 'timoxvasio-host');
  assert.equal(entry.pid, 9100);
  assert.equal(entry.ownedByEngine, true);
  assert.ok(entry.command.includes('TimoxVirtualAsioEngine.exe'));
  assert.deepEqual(w.killed, []);
});

test('hôte absent et exécutable introuvable : refus sans lancement', async () => {
  const w = world({ reachable: () => false });
  await assert.rejects(
    mk(w, { existsImpl: () => false }).prepare(),
    notReady(/introuvable.*TimoxVirtualAsioEngine\.exe/),
  );
  assert.equal(w.spawns.length, 0);
});

test('processus hôte présent mais API injoignable : refus sans lancer ni tuer', async () => {
  const w = world({ reachable: () => false, hosts: [{ pid: 4242, name: 'TimoxVirtualAsioEngine.exe', command: EXE }] });
  await assert.rejects(mk(w).prepare(), notReady(/PID 4242.*injoignable.*aucun second hôte/s));
  assert.equal(w.spawns.length, 0);
  assert.deepEqual(w.killed, []);
});

test('api.ready absent dans le délai : refus et seul le processus lancé est terminé', async () => {
  const registry = tmpRegistry();
  const w = world({ reachable: () => false, hosts: [] });
  await assert.rejects(mk(w, { registry }).prepare(), notReady(/api\.ready.*PID 9100/s));
  assert.deepEqual(w.killed, [9100]);
  assert.deepEqual(registry.entries(), []);
});

test('hôte lancé qui sort avant api.ready : refus avec la cause', async () => {
  const w = world({ reachable: () => false, hosts: [] });
  const spawnImpl = (...a) => {
    const c = w.spawnImpl(...a);
    setImmediate(() => {
      c.stderr.emit('data', Buffer.from('port occupé'));
      c.emit('exit', 1);
    });
    return c;
  };
  await assert.rejects(mk(w, { spawnImpl }).prepare(), notReady(/code 1.*port occupé/s));
});

test('transport arrêté avec pilote : engine.start envoyé une fois sur vasio.api.v1, puis running', async () => {
  const w = world({
    state: body({ state: 'stopped', sampleRate: null, bufferFrames: null }),
    hosts: [{ pid: 4242, name: 'x', command: EXE }],
  });
  const res = await mk(w).prepare();
  assert.equal(w.wsCommands.length, 1);
  assert.equal(w.wsCommands[0].command, 'engine.start');
  assert.equal(typeof w.wsCommands[0].id, 'string');
  assert.deepEqual(w.wsUrls, [['ws://127.0.0.1:52525/api/v1/ws', 'vasio.api.v1']]);
  assert.equal(res.info.state, 'running');
  assert.deepEqual(res.audioClock, { sampleRate: 48000, bufferFrames: 2048 });
  // Idempotence : un second prepare sur un hôte running n'envoie plus rien.
  await mk(w).prepare();
  assert.equal(w.wsCommands.length, 1);
});

test('transport arrêté sans route : prepare rend l’horloge pour lancer scsynth', async () => {
  const w = world({ state: body({ state: 'stopped', sampleRate: 44100, bufferFrames: 256 }), startFlipsTo: null });
  const res = await mk(w).prepare();
  assert.equal(res.info.state, 'stopped');
  assert.deepEqual(res.audioClock, { sampleRate: 44100, bufferFrames: 256 });
  assert.equal(w.wsCommands.length, 1);
});

test('engine.start refusé par TimoxVasio : code et message repris', async () => {
  const w = world({ state: body({ state: 'stopped' }) });
  w.wsFail = true;
  await assert.rejects(mk(w).prepare(), notReady(/AUDIO_ENGINE_UNAVAILABLE.*indisponible/s));
});

test('aucun pilote physique : refus nommant Timox VASIO Control, sans commande', async () => {
  const w = world({ state: body({ state: 'stopped', physicalDriverId: null, sampleRate: null, bufferFrames: null }) });
  await assert.rejects(
    mk(w).prepare(),
    notReady(
      /aucun pilote physique configuré dans TimoxVasio — choisissez le périphérique maître dans Timox VASIO Control/,
    ),
  );
  assert.equal(w.wsCommands.length, 0);
});

test('état error : refus avec lastError ; reconfiguring : attente puis relecture', async () => {
  await assert.rejects(
    mk(world({ state: body({ state: 'error', lastError: 'PHYSICAL_DRIVER_OPEN_FAILED' }) })).prepare(),
    notReady(/PHYSICAL_DRIVER_OPEN_FAILED/),
  );
  const w = world({ state: body({ state: 'reconfiguring' }) });
  setTimeout(() => {
    w.state = body();
  }, 30);
  const res = await mk(w).prepare();
  assert.equal(res.info.state, 'running');
  assert.equal(w.wsCommands.length, 0);
  await assert.rejects(mk(world({ state: body({ state: 'reconfiguring' }) })).prepare(), notReady(/« reconfiguring »/));
});

test('horloge invalide, statut HTTP, corps illisible', async () => {
  await assert.rejects(mk(world({ state: body({ sampleRate: null }) })).prepare(), notReady(/sampleRate/));
  await assert.rejects(mk(world({ state: body({ bufferFrames: 12.5 }) })).prepare(), notReady(/bufferFrames/));
  const w = world();
  await assert.rejects(
    mk(w, { fetchImpl: async () => ({ ok: false, status: 500, json: async () => ({}) }) }).prepare(),
    notReady(/HTTP 500/),
  );
  await assert.rejects(
    mk(w, {
      fetchImpl: async () => ({
        ok: true,
        status: 200,
        json: async () => {
          throw new SyntaxError('x');
        },
      }),
    }).prepare(),
    notReady(/illisible/),
  );
});

test('hôte lancé par le moteur, retrouvé au démarrage suivant : launchedByEngine true, pas de nouveau lancement', async () => {
  const registry = tmpRegistry();
  registry.add({ role: 'timoxvasio-host', pid: 9100, command: `"${EXE}"`, ownedByEngine: true });
  const w = world({ hosts: [{ pid: 9100, name: 'TimoxVirtualAsioEngine.exe', command: `"${EXE}" ` }] });
  const res = await mk(w, { registry }).prepare();
  assert.equal(res.info.launchedByEngine, true);
  assert.equal(w.spawns.length, 0);
  // Un hôte de même PID mais de commande différente n'est pas réputé nôtre.
  const w2 = world({ hosts: [{ pid: 9100, name: 'TimoxVirtualAsioEngine.exe', command: 'autre.exe' }] });
  assert.equal((await mk(w2, { registry }).prepare()).info.launchedByEngine, false);
});

const endpoint = (driverId, channel, name = `Out ${channel}`) => ({
  id: `physical:${driverId}:output:${channel}`,
  name,
  direction: 'output',
  channel,
});
const routedState = (routes = [], extra = {}) => ({
  ...body({ physicalDriverId: 'rme' }),
  configurationRevision: 7,
  physicalDrivers: [
    {
      id: 'rme',
      name: 'RME',
      outputEndpoints: [1, 2, 3, 4, 5].map((c) => endpoint('rme', c)),
      capabilitiesKnown: true,
    },
    { id: 'autre', name: 'Autre', outputEndpoints: [1, 2].map((c) => endpoint('autre', c)), capabilitiesKnown: true },
  ],
  virtualDrivers: [
    {
      id: 'TimoxVasio',
      clients: [
        {
          pid: 4242,
          processStart: '111',
          processName: 'scsynth.exe',
          inputChannels: [1, 2],
          outputChannels: [1, 2, 3, 4],
        },
        { pid: 515, processStart: '222', processName: 'Reaper.exe', inputChannels: [], outputChannels: [1, 2, 3, 4] },
        { pid: 516, processName: 'idle.exe', inputChannels: [], outputChannels: [] },
      ],
    },
  ],
  configuredRoutes: routes,
  ...extra,
});
const foreign = {
  id: 'daw-1',
  sourceEndpointId: 'virtual:TimoxVasio:app:reaper.exe:output:1',
  destinationEndpointId: 'physical:rme:output:1',
  gainDb: -3,
  mute: false,
};
const outSession = (master, cue = null) => ({
  outputChannels: { master: 1, cue: 3 },
  outputDestinations: { master, cue },
});

test('paires physiques : pilote sélectionné seulement, canal impair suivi de son voisin', () => {
  assert.deepEqual(physicalOutputPairs(routedState()), {
    driverId: 'rme',
    driverName: 'RME',
    pairs: [
      { endpointId: 'physical:rme:output:1', name: 'Out 1 / Out 2', channels: [1, 2] },
      { endpointId: 'physical:rme:output:3', name: 'Out 3 / Out 4', channels: [3, 4] },
    ],
  });
  assert.deepEqual(physicalOutputPairs(body({ physicalDriverId: null })).pairs, []);
});

test('routes de sortie : remplace les siennes, garde celles des autres, signale une paire absente', () => {
  const stale = { ...foreign, id: 'scmixer-output-cue-1', sourceEndpointId: 'virtual:TimoxVasio:12:output:3' };
  const plan = plannedRoutes(
    routedState([foreign, stale]),
    outSession('physical:rme:output:3', 'physical:rme:output:7'),
    4242,
  );
  assert.deepEqual(plan.status, { master: 'routed', cue: 'missing', feeds: {} });
  assert.equal(plan.changed, true);
  assert.deepEqual(plan.routes, [
    foreign,
    {
      id: 'scmixer-output-master-1',
      sourceEndpointId: 'virtual:TimoxVasio:4242:output:1',
      destinationEndpointId: 'physical:rme:output:3',
      gainDb: 0,
      mute: false,
    },
    {
      id: 'scmixer-output-master-2',
      sourceEndpointId: 'virtual:TimoxVasio:4242:output:2',
      destinationEndpointId: 'physical:rme:output:4',
      gainDb: 0,
      mute: false,
    },
  ]);
  // Routes déjà en place (TimoxVasio les a enregistrées sous l'identifiant stable de scsynth) : rien à appliquer.
  const stable = plan.routes.slice(1).map((r) => ({
    ...r,
    sourceEndpointId: r.sourceEndpointId.replace('4242', '4242@111'),
  }));
  assert.equal(
    plannedRoutes(routedState([foreign, ...stable]), outSession('physical:rme:output:3'), 4242).changed,
    false,
  );
  const cleared = plannedRoutes(routedState([foreign, ...stable]), outSession(null), 4242);
  assert.deepEqual(cleared.status, { master: 'unassigned', cue: 'unassigned', feeds: {} });
  assert.deepEqual(cleared.routes, [foreign]);
});

test('routes de sortie : configuration.apply avec la révision attendue, relecture après un conflit', async () => {
  const w = world({ startFlipsTo: null, state: routedState([foreign]) });
  let conflicts = 1;
  const Base = w.WebSocketImpl;
  const WebSocketImpl = class extends Base {
    send(text) {
      const msg = JSON.parse(text);
      if (msg.command === 'configuration.apply' && conflicts-- > 0) {
        w.wsCommands.push(msg);
        if (msg.command === 'client.routing.publish' && !w.wsFail) return;
        w.state = { ...w.state, configurationRevision: 8 };
        setImmediate(() =>
          this.emit(
            'message',
            Buffer.from(
              JSON.stringify({
                id: msg.id,
                success: false,
                error: { code: 'CONFIGURATION_CONFLICT', message: 'révision' },
              }),
            ),
          ),
        );
        return;
      }
      super.send(text);
    }
  };
  const status = await mk(w, { WebSocketImpl }).applyRoutes(outSession('physical:rme:output:1'), 4242);
  assert.deepEqual(status, { master: 'routed', cue: 'unassigned', feeds: {} });
  assert.deepEqual(
    w.wsCommands.map((c) => [c.command, c.payload.expectedConfigurationRevision]),
    [
      ['configuration.apply', 7],
      ['configuration.apply', 8],
    ],
  );
  const payload = w.wsCommands[1].payload;
  assert.deepEqual(Object.keys(payload).sort(), ['expectedConfigurationRevision', 'routes']);
  assert.deepEqual(payload.routes[0], foreign);
  assert.equal(payload.routes.length, 3);
});

test('routes de sortie : aucun envoi quand tout est en place ; refus repris dans le message', async () => {
  const w = world({ startFlipsTo: null, state: routedState([foreign]) });
  assert.deepEqual(await mk(w).applyRoutes(outSession(null), 4242), {
    master: 'unassigned',
    cue: 'unassigned',
    feeds: {},
  });
  assert.equal(w.wsCommands.length, 0);
  w.wsFail = true;
  w.failureCode = 'INVALID_ROUTE_DIRECTION';
  await assert.rejects(
    mk(w).applyRoutes(outSession('physical:rme:output:1'), 4242),
    notReady(/routes de SCMixer : INVALID_ROUTE_DIRECTION/),
  );
});

test('applications : clients ASIO avec des sorties, hors scsynth, triés', () => {
  assert.deepEqual(feedingApplications(routedState()), [
    { application: 'Reaper.exe', pid: 515, outputChannels: [1, 2, 3, 4] },
  ]);
});

test("source alimentée : route de l'application vers scsynth, gardée puis attendue quand l'application part", () => {
  const session = {
    ...outSession(null),
    sources: [
      {
        id: 'src-1',
        inputs: [
          { id: 'src-1.in1', first: 5, width: 2, feed: { application: 'reaper.exe', channel: 3 } },
          { id: 'src-1.in2', first: 9, width: 1 },
        ],
      },
    ],
  };
  const plan = plannedRoutes(routedState([foreign]), session, 4242);
  assert.deepEqual(plan.status.feeds, { 'src-1.in1': 'routed' });
  assert.deepEqual(
    plan.routes.slice(1).map((r) => [r.id, r.sourceEndpointId, r.destinationEndpointId]),
    [
      ['scmixer-input-src-1.in1-1', 'virtual:TimoxVasio:515:output:3', 'virtual:TimoxVasio:4242:input:5'],
      ['scmixer-input-src-1.in1-2', 'virtual:TimoxVasio:515:output:4', 'virtual:TimoxVasio:4242:input:6'],
    ],
  );
  // Reaper fermé : TimoxVasio a converti les routes en identifiants stables, SCMixer les garde telles quelles.
  const stored = plan.routes.slice(1).map((r) => ({
    ...r,
    sourceEndpointId: r.sourceEndpointId.replace('515', '515@222'),
    destinationEndpointId: r.destinationEndpointId.replace('4242', '4242@111'),
  }));
  const gone = routedState([foreign, ...stored]);
  gone.virtualDrivers[0].clients = gone.virtualDrivers[0].clients.filter((c) => c.pid !== 515);
  const kept = plannedRoutes(gone, session, 4242);
  assert.equal(kept.changed, true);
  assert.deepEqual(kept.status.feeds, { 'src-1.in1': 'waiting' });
  // Sans route enregistrée, l'entrée attend son application ; une source retirée retire ses routes.
  const waiting = plannedRoutes({ ...gone, configuredRoutes: [foreign] }, session, 4242);
  assert.deepEqual(waiting.status.feeds, { 'src-1.in1': 'waiting' });
  assert.deepEqual(plannedRoutes(routedState([foreign, ...stored]), { ...session, sources: [] }, 4242).routes, [
    foreign,
  ]);
});

test('API 2.0 : aucun ancien profil par exécutable ni défaut global modifié', async () => {
  const w = world();
  assert.equal((await mk(w).prepare()).info.apiVersion, '2.0');
  assert.deepEqual(w.urls, ['http://127.0.0.1:52525/api/v1/state']);
  assert.deepEqual(w.wsCommands, []);
});

test('horloge idle configurée acceptée sans démarrage forcé', async () => {
  const w = world({ state: body({ state: 'idle' }) });
  assert.equal((await mk(w).prepare()).info.state, 'idle');
  assert.deepEqual(w.wsCommands, []);
});

test('deux instances de la même application ne sont pas choisies arbitrairement', () => {
  const state = routedState([]);
  const clients = state.virtualDrivers[0].clients;
  clients.push({ ...clients.find((c) => c.pid === 515), pid: 516, processStart: '333' });
  const session = {
    ...outSession(null),
    sources: [
      {
        id: 'src-1',
        inputs: [{ id: 'src-1.in1', first: 1, width: 2, feed: { application: 'reaper.exe', channel: 3 } }],
      },
    ],
  };
  const plan = plannedRoutes(state, session, 4242);
  assert.equal(plan.status.feeds['src-1.in1'], 'waiting');
  assert.deepEqual(plan.routes, []);
});

const publicationSession = (count = 1) => ({
  sources: Array.from({ length: count }, (_, i) => ({
    id: `src-${i + 1}`,
    name: `Strip ${i + 1}`,
    firstChannel: 2 * i + 1,
    width: 2,
    processing: { input: { gain: 2 }, mix: { volume: 0.25, mute: true, cue: 0.3 } },
    inputs: [{ id: `src-${i + 1}.in1`, first: 2 * i + 1, width: 2 }],
  })),
  outputChannels: { master: 1, cue: 3 },
  outputs: { master: { mix: { volume: 0.8 } }, cue: { mix: { volume: 0.6 } } },
});

test('publication mirrors owning strip controls for each input and preserves 128 disjoint stereo pairs', () => {
  const session = publicationSession(128);
  const payload = timoxRoutingPayload(session, 42, '123');
  assert.equal(payload.sources.length, 128);
  assert.equal(payload.routes.length, 256);
  assert.equal(payload.processStart, '123');
  assert.equal(payload.displayName, 'SCMixer');
  assert.deepEqual(payload.sources[127], {
    id: 'src-128.in1',
    name: 'Strip 128',
    inputChannels: [255, 256],
    gain: 0.5,
    mute: true,
  });
  assert.deepEqual(
    payload.outputs.map(({ gain }) => gain),
    [0.8, 0.6],
  );
  assert.deepEqual(payload.routes.slice(-2), [
    { sourceId: 'src-128.in1', outputId: 'master', gain: 1 },
    { sourceId: 'src-128.in1', outputId: 'cue', gain: 0.3 },
  ]);
  session.sources[0].inputs.push({ id: 'src-1.in2', first: 50, width: 1, name: 'Extra' });
  const multiple = timoxRoutingPayload(session, 42);
  assert.deepEqual(multiple.sources[1], {
    id: 'src-1.in2',
    name: 'Strip 1 · Extra',
    inputChannels: [50],
    gain: 0.5,
    mute: true,
  });
  assert.deepEqual(multiple.routes[3], { sourceId: 'src-1.in2', outputId: 'cue', gain: 0.3 });
});

test('declarative updates coalesce before connection, skip unchanged controls and report asynchronous refusal', async () => {
  const w = world({ startFlipsTo: null });
  const mixer = mk(w);
  const errors = [];
  mixer.on('routingError', (error) => errors.push(error));
  const session = publicationSession();
  mixer.updateRouting(session, 42);
  session.sources[0].processing.mix.volume = 0.4;
  mixer.updateRouting(session, 42);
  await new Promise(setImmediate);
  assert.equal(w.wsCommands.length, 1);
  assert.equal(w.wsCommands[0].payload.sources[0].gain, 0.8);
  mixer.updateRouting(session, 42);
  assert.equal(w.wsCommands.length, 1);
  w.wsFail = true;
  session.sources[0].name = 'Renamed';
  mixer.updateRouting(session, 42);
  await new Promise(setImmediate);
  assert.match(errors[0], /AUDIO_ENGINE_UNAVAILABLE/);
  assert.equal(w.urls.length, 2);
  mixer.clearRouting();
});

test('reconnection republishes the latest declarative controls', async () => {
  const w = world({ startFlipsTo: null });
  const sockets = [];
  class Socket extends w.WebSocketImpl {
    constructor(...args) {
      super(...args);
      sockets.push(this);
    }
  }
  const mixer = mk(w, { WebSocketImpl: Socket });
  const session = publicationSession();
  mixer.updateRouting(session, 42);
  await new Promise(setImmediate);
  sockets[0].readyState = 3;
  sockets[0].emit('close');
  session.sources[0].processing.mix.cue = 0.7;
  mixer.updateRouting(session, 42);
  await new Promise(setImmediate);
  assert.equal(w.wsCommands.length, 2);
  assert.equal(w.wsCommands[1].payload.routes[1].gain, 0.7);
  assert.ok(w.wsCommands[1].payload.revision > w.wsCommands[0].payload.revision);
  mixer.clearRouting();
});

test('préparation par lanceur sans configuration globale', async () => {
  const w = world();
  const mixer = mk(w);
  assert.equal(await mixer.prepareChannels(11, 16, 8), true);
  assert.equal(w.wsCommands[0].command, 'client.routing.prepare');
  assert.deepEqual(w.wsCommands[0].payload, { sclangPid: 11, inputs: 16, outputs: 8 });
});

test('erreur avant attachement depuis le snapshot et depuis le WebSocket', async () => {
  for (const initial of [true, false]) {
    const error = { state: 'error', lastError: { message: 'pilote indisponible' } };
    const w = world({ state: body(initial ? error : {}) });
    const mixer = mk(w);
    const rejected = assert.rejects(mixer.publishInputs(publicationSession(), 42), notReady(/pilote indisponible/));
    if (!initial) {
      await new Promise(setImmediate);
      w.socket.emit('message', JSON.stringify({ event: 'engine.status', payload: error }));
    }
    await rejected;
    mixer.clearRouting();
  }
});

test('publication gérée : retrait de la dernière paire confirmé par lecture de l’état', async () => {
  const w = world({ startFlipsTo: null });
  w.manageInputs = true;
  let reads = 0;
  const mixer = mk(w, {
    fetchImpl: async () => {
      const reports = w.wsCommands.filter((c) => c.command === 'client.routing.publish').map((c) => c.payload);
      if (reads === 1)
        setImmediate(() =>
          w.socket.emit(
            'message',
            JSON.stringify({
              event: 'client.routing.changed',
              payload: { clientRoutings: reports },
            }),
          ),
        );
      const client = {
        pid: 42,
        processStart: '777',
        inputChannels: [9, 10],
        outputChannels: [1, 2, 3, 4],
        activity: { state: 'running', callbackCount: ++reads },
      };
      return {
        ok: true,
        json: async () => ({
          ...body(),
          clientRoutings: reads === 2 ? [] : reports,
          virtualDrivers: [{ id: 'TimoxVasio', clients: [client] }],
        }),
      };
    },
  });
  try {
    await mixer.prepareChannels(11, 256, 8);
    const outputChannels = { master: 1, cue: 3 };
    await mixer.publishInputs(
      { sources: [{ id: 'src-1', name: 'Mixxx', firstChannel: 9, width: 2 }], outputChannels },
      42,
    );
    await mixer.publishInputs({ sources: [], outputChannels }, 42);
    assert.equal(reads, 5);
    const [, add, remove] = w.wsCommands;
    assert.ok(!('id' in add) && !('id' in remove));
    assert.equal(add.payload.manageInputs, true);
    assert.equal(remove.payload.manageInputs, true);
    assert.equal(remove.payload.processStart, '777');
    assert.deepEqual(remove.payload.sources, []);
    assert.deepEqual(remove.payload.routes, []);
    assert.ok(remove.payload.revision > add.payload.revision);
  } finally {
    mixer.clearRouting();
  }
});

test('une lecture d’état retardée ne court-circuite pas la publication suivante', { timeout: 2000 }, async () => {
  const w = world({ startFlipsTo: null });
  const client = { pid: 42, processStart: '777' };
  const state = { ...body(), virtualDrivers: [{ id: 'TimoxVasio', clients: [client] }] };
  let release;
  const mixer = mk(w, {
    fetchImpl: async () => {
      if (w.wsCommands.length === 1)
        await new Promise((resolve) => {
          release = resolve;
        });
      return { ok: true, json: async () => state };
    },
  });
  const first = assert.rejects(mixer.publishInputs(publicationSession(), 42), notReady(/remplacée/));
  await new Promise(setImmediate);
  assert.equal(w.wsCommands.length, 1);
  const second = assert.rejects(mixer.publishInputs(publicationSession(), 42), notReady(/annulée/));
  await first;
  await new Promise(setImmediate);
  release();
  await new Promise(setImmediate);
  assert.equal(w.wsCommands.length, 2);
  mixer.clearRouting();
  await second;
});

test('configuration sans événement : un envoi, une lecture différée puis une erreur explicite', async () => {
  const w = world({
    state: { ...body(), virtualDrivers: [{ id: 'TimoxVasio', clients: [{ pid: 42, processStart: '777' }] }] },
  });
  const mixer = mk(w, { timeouts: { publicationDelay: 10, command: 100, poll: 1 } });
  try {
    const pending = assert.rejects(mixer.publishInputs(publicationSession(), 42), notReady(/Révision absente/));
    await new Promise(setImmediate);
    assert.equal(w.urls.length, 1);
    await pending;
    assert.equal(w.wsCommands.length, 1);
    assert.equal(w.urls.length, 2);
  } finally {
    mixer.clearRouting();
  }
});

test('refus sans id et remplacement du processus pendant le contrôle', async () => {
  for (const replaced of [false, true]) {
    const w = world({ startFlipsTo: null });
    w.manageInputs = true;
    const mixer = mk(w, {
      fetchImpl: async () => {
        const report = w.wsCommands.find((c) => c.command === 'client.routing.publish')?.payload;
        const client = { pid: 42, processStart: replaced && report ? '888' : '777' };
        return {
          ok: true,
          json: async () => ({
            ...body(),
            virtualDrivers: [{ id: 'TimoxVasio', clients: [client] }],
            clientRoutingErrors: report
              ? [
                  { ...report, revision: 0, error: { message: 'ancien' } },
                  { ...report, error: { code: 'CLIENT_NOT_ATTACHED', message: 'ASIO input resize failed' } },
                ]
              : [],
          }),
        };
      },
    });
    try {
      await mixer.prepareChannels(11, 256, 8);
      await assert.rejects(
        mixer.publishInputs(publicationSession(), 42),
        notReady(replaced ? /remplacée/ : /ASIO input resize failed/),
      );
      assert.equal(w.wsCommands.length, 2);
      assert.ok(!('id' in w.wsCommands[1]));
    } finally {
      mixer.clearRouting();
    }
  }
});

test('un événement pendant le GET invalide une lecture périmée avant activation', async () => {
  for (const disconnect of [true, false]) {
    const w = world({ startFlipsTo: null });
    let reads = 0;
    const mixer = mk(w, {
      fetchImpl: async () => {
        ++reads;
        const client = {
          pid: 42,
          processStart: '777',
          inputChannels: [1, 2],
          outputChannels: [1, 2, 3, 4],
          activity: { state: 'running', callbackCount: reads },
        };
        const snapshot = {
          ...body({ state: !disconnect && reads === 2 ? 'idle' : 'running' }),
          virtualDrivers: [{ id: 'TimoxVasio', clients: disconnect && reads === 3 ? [] : [client] }],
          clientRoutings: w.wsCommands.map((c) => c.payload),
        };
        if (reads === 2)
          w.socket.emit(
            'message',
            JSON.stringify(
              disconnect
                ? { event: 'devices.changed', payload: { virtualDrivers: [] } }
                : { event: 'engine.status', payload: { state: 'running' } },
            ),
          );
        return { ok: true, json: async () => snapshot };
      },
    });
    try {
      const result = mixer.publishInputs(publicationSession(), 42);
      if (disconnect) await assert.rejects(result, notReady(/déconnectée/));
      else await result;
      assert.equal(reads, 3);
      assert.equal(w.wsCommands.length, 1);
    } finally {
      mixer.clearRouting();
    }
  }
});

test('arrêt des callbacks pendant le GET puis reprise sans nouvelle publication', async () => {
  const w = world({ startFlipsTo: null });
  const activity = (state, callbackCount) =>
    w.socket.emit(
      'message',
      JSON.stringify({
        event: 'clients.activity',
        payload: { clients: [{ pid: 42, activity: { state, callbackCount } }] },
      }),
    );
  let reads = 0;
  const mixer = mk(w, {
    fetchImpl: async () => {
      ++reads;
      const client = {
        pid: 42,
        processStart: '777',
        inputChannels: [1, 2],
        outputChannels: [1, 2, 3, 4],
        activity: { state: reads === 3 ? 'stopped' : 'running', callbackCount: reads },
      };
      if (reads >= 2) activity('stopped', 3);
      return {
        ok: true,
        json: async () => ({
          ...body(),
          virtualDrivers: [{ id: 'TimoxVasio', clients: [client] }],
          clientRoutings: w.wsCommands.map((c) => c.payload),
        }),
      };
    },
  });
  try {
    let confirmed = false;
    const pending = mixer.publishInputs(publicationSession(), 42).then(() => {
      confirmed = true;
    });
    await new Promise(setImmediate);
    assert.equal(confirmed, true);
    assert.equal(mixer.routesReady, false);
    assert.equal(reads, 2);
    activity('running', 4);
    await pending;
    assert.equal(w.wsCommands.length, 1);
    assert.equal(mixer.routesReady, true);
    assert.equal(reads, 2);
  } finally {
    mixer.clearRouting();
  }
});

test('configuration à l’arrêt puis ouverture des buffers et reprise sans republier', async () => {
  const w = world({ startFlipsTo: null });
  const client = {
    pid: 42,
    processStart: '777',
    announcedInputChannels: 8,
    announcedOutputChannels: 8,
    inputChannels: [],
    outputChannels: [],
    activity: { state: 'stopped', callbackCount: 0 },
  };
  const devices = { virtualDrivers: [{ id: 'TimoxVasio', clients: [client] }] };
  let reads = 0;
  const mixer = mk(w, {
    fetchImpl: async () => {
      reads++;
      return {
        ok: true,
        json: async () =>
          structuredClone({
            ...body({ state: 'stopped' }),
            ...devices,
            clientRoutings: w.wsCommands.map((c) => c.payload),
          }),
      };
    },
  });
  const notify = (event, payload) => w.socket.emit('message', JSON.stringify({ event, payload }));
  let resumed = 0;
  mixer.on('routingActive', () => resumed++);
  try {
    await mixer.publishInputs(publicationSession(), 42);
    assert.equal(mixer.routesReady, false);
    notify('engine.status', { state: 'running' });
    client.inputChannels = [1, 2];
    client.outputChannels = [1, 2, 3, 4];
    notify('devices.changed', devices);
    assert.equal(mixer.routesReady, false);
    for (const callbackCount of [1, 2])
      notify('clients.activity', { clients: [{ pid: 42, activity: { state: 'running', callbackCount } }] });
    assert.equal(mixer.routesReady, true);
    assert.equal(resumed, 1);
    assert.equal(w.wsCommands.length, 1);
    assert.equal(reads, 2);
  } finally {
    mixer.clearRouting();
  }
});
