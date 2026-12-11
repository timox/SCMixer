import test from 'node:test';
import assert from 'node:assert/strict';
import { EventEmitter, once } from 'node:events';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { TimoxVasioClient, timoxRoutingPayload } from '../src/runtime/timoxvasio-client.js';
import { emptySession, addSource } from '../src/session/session-model.js';
import { defaultSourceProcessing } from '../src/contract/schemas.js';
import { ProcessRegistry } from '../src/runtime/process-registry.js';

const EXE = 'C:\\Program Files\\TimoxVasio\\resources\\backend\\TimoxVirtualAsioEngine.exe';
const sourceSession = (sources) => sources.reduce((session, source) => addSource(session, source).session, emptySession());

test('publication : chaque tranche nommée conserve ses canaux et ses départs Master/Cue', () => {
  const session = sourceSession([{name:'Deck A', firstChannel:1, width:2}, {name:'Deck B', firstChannel:5, width:2}]);
  session.sources[0].processing.input.gain = 0.5;
  session.sources[0].processing.mix.volume = 0.4;
  session.sources[0].processing.mix.cue = 0.7;
  session.sources[1].processing.mix.mute = true;
  session.outputs.master.mix.volume = 0.8;
  const result = timoxRoutingPayload(session, 42, '4200');
  assert.equal(result.displayName, 'SCMixer');
  assert.equal(result.processStart, '4200');
  assert.deepEqual(result.sources.map(s=>({id:s.id,name:s.name,inputChannels:s.inputChannels,gain:s.gain,mute:s.mute})), [
    {id:'src-1',name:'Deck A',inputChannels:[1,2],gain:0.2,mute:false},
    {id:'src-2',name:'Deck B',inputChannels:[5,6],gain:1,mute:true},
  ]);
  assert.deepEqual(result.outputs.map(s=>[s.id,s.outputChannels,s.gain]), [['master',[1,2],0.8],['cue',[3,4],1]]);
  assert.deepEqual(result.routes, [
    {sourceId:'src-1',outputId:'master',gain:1}, {sourceId:'src-1',outputId:'cue',gain:0.7},
    {sourceId:'src-2',outputId:'master',gain:1}, {sourceId:'src-2',outputId:'cue',gain:0},
  ]);
  assert.equal('cables' in result, false);
});

test('publication : N tranches stéréo couvrent les 256 canaux sans plafond à quatre', () => {
  const session = emptySession();
  session.sources = Array.from({length:128}, (_,i)=>({id:`src-${i+1}`,name:`Entrée ${i+1}`,firstChannel:2*i+1,width:2,processing:defaultSourceProcessing()}));
  const result = timoxRoutingPayload(session,42);
  assert.equal(result.sources.length,128);
  assert.deepEqual(result.sources[127].inputChannels,[255,256]);
  assert.equal(result.routes.length,256);
});
const body = (engine = {}, apiVersion = '2.0') => ({
  apiVersion,
  engine: { state: 'running', physicalDriverId: 'drv', sampleRate: 48000, bufferFrames: 2048, lastError: null, ...engine },
});
const notReady = (re) => (e) => e.code === 'TIMOXVASIO_NOT_READY' && e.status === 409 && re.test(e.message);

/** Hôte simulé : état modifiable, joignable ou non selon l'URL. */
function world({ reachable = () => true, state = body(), hosts = [], startFlipsTo = 'running' } = {}) {
  const w = {
    reachable, state, hosts, urls: [], spawns: [], wsCommands: [], wsUrls: [], wsSockets: [], killed: [],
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
        w.wsSockets.push(this);
        setImmediate(() => {
          this.readyState = this.constructor.OPEN;
          this.emit('open');
        });
      }
      send(text) {
        const msg = JSON.parse(text);
        w.wsCommands.push(msg);
        setImmediate(() => {
          this.emit('message', Buffer.from(JSON.stringify({ event: 'engine.status', payload: {} })));
          if (w.wsFail) {
            this.emit('message', Buffer.from(JSON.stringify({ id: msg.id, success: false, error: { code: 'AUDIO_ENGINE_UNAVAILABLE', message: 'indisponible' } })));
            return;
          }
          if (startFlipsTo) w.state = body({ state: startFlipsTo });
          this.emit('message', Buffer.from(JSON.stringify({ id: msg.id, success: true, result: { accepted: true } })));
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
      child.kill = () => { w.killed.push(child.pid); };
      child.unref = () => {};
      w.spawns.push({ exe, args, opts, child });
      if (w.apiReadyPort) setImmediate(() => child.stdout.emit('data', Buffer.from(`{"event":"api.ready","port":${w.apiReadyPort}}\n`)));
      return child;
    },
  };
  return w;
}

const mk = (w, extra = {}) => new TimoxVasioClient({
  apiUrl: 'http://127.0.0.1:52525/', fetchImpl: w.fetchImpl, WebSocketImpl: w.WebSocketImpl, spawnImpl: w.spawnImpl,
  listHostProcesses: w.listHostProcesses, engineExe: EXE, existsImpl: w.existsImpl,
  timeouts: { read: 50, ready: 60, command: 200, running: 150, reconfiguring: 100, poll: 5 }, ...extra,
});
const tmpRegistry = () => new ProcessRegistry({ dataDir: fs.mkdtempSync(path.join(os.tmpdir(), 'mx-tv-')), listProcesses: async () => [] });

test('publication actualisée : noms et niveaux confirmés sans attendre de callbacks ni republier à vide', async () => {
  const w = world({startFlipsTo:null});
  const mixer = mk(w);
  const session = sourceSession([{name:'Deck A',firstChannel:1,width:2}]);
  try {
    mixer.updateRouting(session,42);
    session.sources[0].name='Voix';
    session.sources[0].processing.mix.volume=0.25;
    mixer.updateRouting(session,42);
    await new Promise(resolve=>setImmediate(resolve));
    assert.equal(w.wsCommands.length,1);
    assert.equal(w.wsCommands[0].payload.sources[0].name,'Voix');
    assert.equal(w.wsCommands[0].payload.sources[0].gain,0.25);
    mixer.updateRouting(structuredClone(session),42);
    assert.equal(w.wsCommands.length,1);
    session.outputs.master.mix.volume=0.5;
    mixer.updateRouting(session,42);
    assert.equal(w.wsCommands.length,2);
    assert.equal(w.wsCommands[1].payload.outputs[0].gain,0.5);
    assert.equal(w.urls.length,0);
    assert.ok(w.wsCommands.every(command=>command.command==='client.routing.publish'));
  } finally { mixer.clearRouting(); }
});

test('publication actualisée : refus signalé et reconnexion avec la dernière description', async () => {
  const w=world({startFlipsTo:null});
  const mixer=mk(w);
  const session=sourceSession([{name:'Deck A',firstChannel:1,width:2}]);
  try {
    w.wsFail=true;
    const refused=once(mixer,'routingError');
    mixer.updateRouting(session,42);
    assert.match((await refused)[0],/Publication du routage.*refusée/);
    w.wsFail=false;
    w.wsSockets[0].emit('close');
    session.sources[0].name='Deck B';
    mixer.updateRouting(session,42);
    await new Promise(resolve=>setImmediate(resolve));
    assert.equal(w.wsSockets.length,2);
    assert.equal(w.wsCommands.at(-1).payload.sources[0].name,'Deck B');
    assert.ok(w.wsCommands.at(-1).payload.revision>w.wsCommands[0].payload.revision);
  } finally { mixer.clearRouting(); }
});

test('publication des entrées : attend les canaux alloués et des callbacks actifs après acquittement', { timeout: 2000 }, async () => {
  const w = world({ startFlipsTo: null });
  const states = [
    { channels: [1], callbacks: 1 },
    { channels: [1, 2], callbacks: 1 },
    { channels: [1, 2], callbacks: 2 },
  ];
  let readingsBeforeAttachment = 0;
  const mixer = mk(w, {
    fetchImpl: async () => {
      if (!w.wsCommands.length && readingsBeforeAttachment++ === 0) {
        return { ok: true, json: async () => body({ state: 'stopped' }) };
      }
      const { channels, callbacks } = w.wsCommands.length ? states.shift() : { channels: [], callbacks: 0 };
      return { ok: true, json: async () => ({
        ...body(),
        clientRoutings: w.wsCommands.map((command) => command.payload),
        virtualDrivers: [{ id: 'TimoxVasio', clients: [{
          pid: 42, inputChannels: channels, activity: { state: 'running', callbackCount: callbacks },
        }] }],
      }) };
    },
  });
  try {
    await mixer.publishInputs({ ...sourceSession([{name:'Micro',firstChannel:2,width:1}]), outputChannels: { master: 5, cue: 1 } }, 42);
    assert.equal(readingsBeforeAttachment, 2);
    assert.equal(states.length, 0);
    assert.equal(w.wsCommands[0].command, 'client.routing.publish');
    assert.deepEqual(w.wsCommands[0].payload.sources[0].inputChannels, [2]);
    assert.deepEqual(w.wsCommands[0].payload.outputs.map((output) => output.outputChannels), [[5, 6], [1, 2]]);
    assert.deepEqual(w.wsCommands[0].payload.routes, [
      {sourceId:'src-1',outputId:'master',gain:1}, {sourceId:'src-1',outputId:'cue',gain:0},
    ]);
  } finally {
    mixer.clearRouting();
  }
});

test('publication des entrées : clearRouting interrompt la vérification après acquittement', { timeout: 2000 }, async () => {
  const w = world({ startFlipsTo: null });
  let polled;
  const firstPoll = new Promise((resolve) => { polled = resolve; });
  const mixer = mk(w, {
    fetchImpl: async () => {
      if (w.wsCommands.length) polled();
      return { ok: true, json: async () => ({
        ...body(), virtualDrivers: [{ id: 'TimoxVasio', clients: [{ pid: 42 }] }],
      }) };
    },
  });
  const publishing = mixer.publishInputs(sourceSession([{name:'Micro',firstChannel:1,width:1}]), 42);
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
    apiUrl: 'http://127.0.0.1:52525', apiVersion: '2.0', hostPid: 4242, launchedByEngine: false, physicalDriverId: 'drv', state: 'running',
  });
  assert.deepEqual(w.urls, ['http://127.0.0.1:52525/api/v1/state']);
  assert.equal(w.spawns.length, 0);
  assert.equal(w.wsCommands.length, 0);
});

test('API 2.0 exigée ; API 1.0 et 1.1 refusées', async () => {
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
  await assert.rejects(mk(w, { existsImpl: () => false }).prepare(), notReady(/introuvable.*TimoxVirtualAsioEngine\.exe/));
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
  const spawnImpl = (...a) => { const c = w.spawnImpl(...a); setImmediate(() => { c.stderr.emit('data', Buffer.from('port occupé')); c.emit('exit', 1); }); return c; };
  await assert.rejects(mk(w, { spawnImpl }).prepare(), notReady(/code 1.*port occupé/s));
});

test('transport arrêté avec pilote : engine.start envoyé une fois sur vasio.api.v1, puis running', async () => {
  const w = world({ state: body({ state: 'stopped', sampleRate: null, bufferFrames: null }), hosts: [{ pid: 4242, name: 'x', command: EXE }] });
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
  await assert.rejects(mk(w).prepare(), notReady(/aucun pilote physique configuré dans TimoxVasio — choisissez le périphérique maître dans Timox VASIO Control/));
  assert.equal(w.wsCommands.length, 0);
});

test('état error : refus avec lastError ; reconfiguring : attente puis relecture', async () => {
  await assert.rejects(mk(world({ state: body({ state: 'error', lastError: 'PHYSICAL_DRIVER_OPEN_FAILED' }) })).prepare(), notReady(/PHYSICAL_DRIVER_OPEN_FAILED/));
  const w = world({ state: body({ state: 'reconfiguring' }) });
  setTimeout(() => { w.state = body(); }, 30);
  const res = await mk(w).prepare();
  assert.equal(res.info.state, 'running');
  assert.equal(w.wsCommands.length, 0);
  await assert.rejects(mk(world({ state: body({ state: 'reconfiguring' }) })).prepare(), notReady(/« reconfiguring »/));
});

test('horloge invalide, statut HTTP, corps illisible', async () => {
  await assert.rejects(mk(world({ state: body({ sampleRate: null }) })).prepare(), notReady(/sampleRate/));
  await assert.rejects(mk(world({ state: body({ bufferFrames: 12.5 }) })).prepare(), notReady(/bufferFrames/));
  const w = world();
  await assert.rejects(mk(w, { fetchImpl: async () => ({ ok: false, status: 500, json: async () => ({}) }) }).prepare(), notReady(/HTTP 500/));
  await assert.rejects(mk(w, { fetchImpl: async () => ({ ok: true, status: 200, json: async () => { throw new SyntaxError('x'); } }) }).prepare(), notReady(/illisible/));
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

test('horloge idle configurée : scsynth peut démarrer sans forcer engine.start', async () => {
  const w = world({ state: body({ state: 'idle' }) });
  const res = await mk(w).prepare();
  assert.deepEqual(res.audioClock, { sampleRate: 48000, bufferFrames: 2048 });
  assert.equal(res.info.state, 'idle');
  assert.equal(w.wsCommands.length, 0);
});
