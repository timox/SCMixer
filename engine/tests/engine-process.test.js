import { execFile } from 'node:child_process';
import dgram from 'node:dgram';
import { promisify } from 'node:util';
import { WindowsAudio } from '../src/runtime/asio.js';
import test from 'node:test';
import assert from 'node:assert/strict';
import { EventEmitter, once } from 'node:events';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { EngineProcess } from '../src/runtime/engine-process.js';
import { ProcessRegistry } from '../src/runtime/process-registry.js';
import { SessionStore } from '../src/session/session-store.js';
import {
  addSource,
  removeSource,
  patchSource,
  setOutputStage,
  setSourceStage,
  setOutputDestination,
} from '../src/session/session-model.js';
import { ApiError } from '../src/contract/errors.js';
import { defaultOutput } from '../src/contract/schemas.js';
import { fakeTimoxVasio } from './helpers/api-harness.js';

const wait = (ms) => new Promise((r) => setTimeout(r, ms));

class FakeListener extends EventEmitter {
  started = 0;
  stopped = 0;
  async start() {
    this.started += 1;
    return 45678;
  }
  stop() {
    this.stopped += 1;
  }
}

class FakeLang extends EventEmitter {
  constructor(listener, opts = {}) {
    super();
    this.listener = listener;
    this.opts = opts;
    this.calls = [];
    this.process = { pid: 7001, spawnfile: 'sclang.exe', spawnargs: ['sclang.exe', '-u', '57131'] };
    this.quitCalled = false;
  }
  async executeFile(file) {
    this.calls.push(`file:${path.basename(file)}`);
    this.bootSource = fs.readFileSync(file, 'utf8');
    if (this.opts.outputOnExecute) this.factoryOptions.onOutput('stdout', this.opts.outputOnExecute);
  }
  async interpret(text) {
    // Commande longue : la file la transmet par un fichier chargé (command-queue.js, MAX_INLINE_BYTES).
    const load = /^"(.+\.scd)"\.load$/.exec(text);
    const code = load ? fs.readFileSync(load[1], 'utf8') : text;
    this.calls.push(code);
    if (code.includes('~mxBootState')) return this.opts.bootState ? this.opts.bootState() : 1;
    if (code.includes('s.pid')) return [7002, 57130, 'C:\\SC\\scsynth.exe'];
    if (code.includes('~mxModels')) return [this.opts.companderD ?? true, this.opts.faustRMS ?? false];
    const m = /~mxAck\.\((\d+), "ok"/.exec(code);
    if (m) {
      const failing = this.opts.failWhen?.(code);
      const hold = this.opts.holdWhen?.(code);
      if (hold) {
        this.held = Number(m[1]);
        return undefined;
      }
      setImmediate(() =>
        this.listener.emit('message', {
          address: '/mx/ack',
          args: failing
            ? [Number(m[1]), 'error', 'erreur simulée']
            : [Number(m[1]), 'ok', this.opts.payload?.(code) ?? ''],
        }),
      );
    }
    return undefined;
  }
  release() {
    this.listener.emit('message', { address: '/mx/ack', args: [this.held, 'ok', ''] });
  }
  async quit() {
    this.quitCalled = true;
  }
  crash() {
    this.emit('exit', 1);
  }
  /** Codes de commandes exécutées (hors boot), sans l'enveloppe fork. */
  commands() {
    return this.calls.filter((c) => c.includes('~mxAck.('));
  }
}

function setup(opts = {}) {
  const dataDir = fs.mkdtempSync(path.join(os.tmpdir(), 'mx-eng-'));
  const store = new SessionStore(dataDir);
  if (opts.session) store.save(opts.session);
  const listener = new FakeListener();
  const langs = [];
  const listProcesses = opts.listProcesses ?? (async () => []);
  const registry = new ProcessRegistry({ dataDir, listProcesses });
  const engine = new EngineProcess({
    impulseRenderer: async () => {
      throw Error('Rendu SuperCollider absent de ce banc simulé.');
    },
    verifyPorts: async () => {},
    store,
    dataDir,
    registry,
    listenerFactory: () => listener,
    langFactory: async (o) => {
      const lang = new FakeLang(listener, opts.lang);
      lang.factoryOptions = o;
      langs.push(lang);
      return lang;
    },
    ...(opts.engine ?? {}),
    resolveScsynth:
      opts.resolveScsynth ??
      (async () => ({
        launcher: { processId: 7002, parentProcessId: 7001, commandLine: 'cmd.exe /c scsynth' },
        server: { processId: 7003, parentProcessId: 7002, commandLine: 'scsynth.exe -u 57130', serverPort: 57130 },
      })),
    isAlive: opts.isAlive ?? (() => false),
    killProcess: opts.killProcess ?? (() => {}),
    watchIntervalMs: opts.watchIntervalMs ?? 0,
    timoxVasio: opts.timoxVasio ?? fakeTimoxVasio(),
  });
  return { engine, store, listener, langs, dataDir, registry };
}

const sessionWithSource = () => addSource(setup().store.load(), { name: 'Entrée', firstChannel: 1, width: 2 }).session;

test('Arrêter annule le démarrage en attente de TimoxVasio', { timeout: 3000 }, async () => {
  let rejectActivation;
  const timoxVasio = {
    ...fakeTimoxVasio(),
    publishInputs: () =>
      new Promise((_, reject) => {
        rejectActivation = reject;
      }),
    clearRouting: () => rejectActivation?.(new Error('Activation annulée')),
  };
  const { engine, langs } = setup({ timoxVasio, session: sessionWithSource() });
  const cancelled = assert.rejects(engine.start(), (e) => e.code === 'ENGINE_NOT_RUNNING');
  while (engine.state().status !== 'waitingTimox') await once(engine, 'state');
  assert.equal((await engine.stop()).status, 'stopped');
  await cancelled;
  assert.equal(langs[0].quitCalled, true);
});

test('mutate avant start : ENGINE_NOT_RUNNING', async () => {
  const { engine } = setup();
  await assert.rejects(
    engine.mutate((s) => ({ session: s, code: 'x' })),
    (e) => e.code === 'ENGINE_NOT_RUNNING' && e.status === 409,
  );
});

test("start exécute applySessionCode avant d'émettre running", async () => {
  const { engine, langs } = setup({ session: sessionWithSource() });
  const states = [];
  engine.on('state', (s) => states.push(s.status));
  const state = await engine.start();
  assert.deepEqual(states, ['starting', 'restoring', 'running']);
  assert.equal(state.status, 'running');
  assert.equal(state.scsynthPid, 7003);
  assert.deepEqual(state.models, { Compander: true, CompanderD: true, FaustRMS: false });
  assert.deepEqual(state.timoxVasio, {
    apiUrl: 'http://127.0.0.1:52525',
    apiVersion: '2.0',
    hostPid: 4242,
    launchedByEngine: false,
    physicalDriverId: 'drv',
    state: 'running',
  });
  const cmds = langs[0].commands();
  assert.equal(cmds.length, 1);
  assert.match(cmds[0], /~mxAddSource\.\("src-1", 0, \[1, 2\], 2,/);
  assert.match(cmds[0], /~mxOutputApply\.\(\\master, \[\(op: \\ensure, key: \\infraHpf, def: \\mx_output_infraHpf, /);
});

test('start remplace les jetons et fixe les ports sclang et scsynth', async () => {
  const { engine, langs } = setup();
  await engine.start();
  const src = langs[0].bootSource;
  assert.match(src, /ASIO : TimoxVasio/);
  assert.match(src, /sampleRate = 48000;/);
  assert.match(src, /hardwareBufferSize = 2048;/);
  assert.doesNotMatch(src, /__MX_/);
  assert.ok(langs[0].factoryOptions.langPort);
  assert.notEqual(langs[0].factoryOptions.langPort, 57120);
  assert.match(src, /45678/);
  assert.ok(langs[0].factoryOptions.includePaths.some((p) => p.replaceAll('\\', '/').endsWith('sc/plugins')));
});

test('start fixe les options de scsynth calculées : bus, interconnexions, nœuds, mémoire', async () => {
  const { engine, langs } = setup();
  await engine.start();
  const src = langs[0].bootSource;
  // Session vide : une seule paire d'entrées ouverte (premier bus privé 10, 10 + 8 + 256 canaux + 256 commandes -> 1024).
  assert.match(src, /numInputBusChannels = 2;/);
  assert.match(src, /numOutputBusChannels = 8;/);
  assert.match(src, /numAudioBusChannels = 1024;/);
  assert.match(src, /numWireBufs = 2048;/);
  assert.match(src, /maxNodes = 8192;/);
  assert.match(src, /memSize = 163840;/);
  assert.match(src, /~mxSynthDefTimeout = 5;/);
  assert.match(src, /blockSize = 64;/);
  assert.doesNotMatch(src, /numAudioBusChannels = 2048|numWireBufs = 8192|memSize = 262144/);
  assert.equal(engine.state().openInputChannels, 2);
});

test('le dimensionnement choisi est journalisé dans sclang.log à chaque démarrage', async () => {
  const { engine, dataDir } = setup();
  await engine.start();
  await engine.stop();
  await engine.start();
  const log = fs.readFileSync(path.join(dataDir, 'logs', 'sclang.log'), 'utf8');
  const lines = log.split('\n').filter((l) => l.includes('MX-SIZING'));
  assert.equal(lines.length, 2);
  assert.match(lines[0], /"numWireBufs":2048/);
  assert.match(lines[0], /"maxNodes":8192/);
  assert.match(lines[0], /"memSize":163840/);
  assert.match(lines[0], /"maxSources":256/);
  await engine.stop();
});

test('mutation au-delà du dimensionnement : ENGINE_RESTART_REQUIRED 409, aucune commande, session inchangée', async () => {
  const { engine, langs } = setup({ engine: { sizing: { maxSourceWidth: 2, maxSources: 1 } } });
  await engine.start();
  const before = engine.session();
  const commands = langs[0].commands().length;
  await assert.rejects(
    engine.mutate((s) => ({ session: addSource(s, { name: 'A', firstChannel: 1, width: 3 }).session, code: 'x' })),
    (e) => e.code === 'ENGINE_RESTART_REQUIRED' && e.status === 409 && /largeur/i.test(e.message),
  );
  assert.deepEqual(engine.session(), before);
  assert.equal(langs[0].commands().length, commands);
  await engine.mutate((s) => ({
    session: addSource(s, { name: 'A', firstChannel: 1, width: 2 }).session,
    code: 'nil',
  }));
  await assert.rejects(
    engine.mutate((s) => ({ session: addSource(s, { name: 'B', firstChannel: 3, width: 1 }).session, code: 'x' })),
    (e) => e.code === 'ENGINE_RESTART_REQUIRED' && /sources/i.test(e.message),
  );
  assert.equal(engine.session().sources.length, 1);
  assert.equal(langs[0].commands().filter((c) => c.includes('{ x')).length, 0);
  await engine.stop();
});

test('start refuse, avant tout démarrage de sclang, une session persistée au-delà du dimensionnement', async () => {
  const { engine, langs } = setup({
    session: sessionWithSource(),
    engine: { sizing: { maxSourceWidth: 1, maxSources: 1 } },
  });
  await assert.rejects(engine.start(), (e) => e.code === 'ENGINE_RESTART_REQUIRED' && e.status === 409);
  assert.equal(langs.length, 0);
  assert.equal(engine.state().status, 'stopped');
});

test("start : l'échec annoncé par engine.scd (MX-ENGINE-FAIL) devient la cause de l'ApiError, sans attendre un délai", async () => {
  const cause = 'Bus.audio alloué avant le boot du serveur (allocateur non reconstruit)';
  const { engine, dataDir } = setup({
    lang: {
      outputOnExecute: `MX-ENGINE-FAIL ${cause}
`,
      bootState: () => 0,
    },
  });
  const started = Date.now();
  await assert.rejects(
    engine.start(),
    (e) =>
      e.code === 'SC_COMMAND_FAILED' &&
      e.status === 502 &&
      e.message.includes(cause) &&
      e.message.includes('sclang a refusé le démarrage'),
  );
  assert.ok(Date.now() - started < 5000, 'doit échouer immédiatement, pas sur un délai');
  assert.equal(engine.state().status, 'failed');
  assert.ok(engine.state().error.includes(cause));
  assert.match(fs.readFileSync(path.join(dataDir, 'logs', 'sclang.log'), 'utf8'), /MX-ENGINE-FAIL Bus.audio/);
});

test('mutate pendant restoring : ENGINE_BUSY', async () => {
  const { engine, langs } = setup({ lang: { holdWhen: () => true }, session: sessionWithSource() });
  const starting = engine.start();
  while (engine.state().status !== 'restoring') await wait(5);
  await assert.rejects(
    engine.mutate((s) => ({ session: s, code: 'x' })),
    (e) => e.code === 'ENGINE_BUSY',
  );
  langs[0].release();
  await starting;
  assert.equal(engine.state().status, 'running');
});

test('échec sclang : session et fichier inchangés, aucun événement session', async () => {
  const { engine, store } = setup({ lang: { failWhen: (c) => c.includes('BOOM') } });
  await engine.start();
  const before = fs.existsSync(store.file) ? fs.readFileSync(store.file, 'utf8') : null;
  const sessions = [];
  engine.on('session', (e) => sessions.push(e));
  await assert.rejects(
    engine.mutate((s) => ({
      session: setOutputStage(s, 'master', 'mix', { ...defaultOutput().mix, volume: 0.2 }),
      code: 'BOOM',
    })),
    (e) => e.code === 'SC_COMMAND_FAILED',
  );
  assert.equal(engine.session().outputs.master.mix.volume, 1);
  assert.equal(fs.existsSync(store.file) ? fs.readFileSync(store.file, 'utf8') : null, before);
  assert.equal(sessions.length, 0);
});

test('mutate valide, enregistre puis émet session ; meterIds alloués et libérés', async () => {
  const { engine, store } = setup();
  await engine.start();
  const events = [];
  engine.on('session', (e) => events.push(e));
  let id;
  await engine.mutate((s, { meterIdFor }) => {
    const r = addSource(s, { name: 'A', firstChannel: 1, width: 2 });
    id = r.source.id;
    return { session: r.session, code: `add(${meterIdFor(id)})` };
  });
  assert.equal(engine.resolveSourceId(0), id);
  assert.equal(store.load().sources.length, 1);
  assert.equal(events.length, 1);
  assert.equal(events[0].session.sources.length, 1);
  await engine.mutate((s) => ({ session: removeSource(s, id), code: 'rm' }));
  assert.equal(engine.resolveSourceId(0), undefined);
  await engine.mutate((s, { meterIdFor }) => {
    const r = addSource(s, { name: 'B', firstChannel: 1, width: 2 });
    return { session: r.session, code: `add(${meterIdFor(r.source.id)})` };
  });
  assert.equal(engine.resolveSourceId(1) !== undefined, true);
});

test('50 mutate eq successifs : ordre, valeur finale, générations strictement croissantes', async () => {
  const { engine, langs } = setup();
  await engine.start();
  const gens = [];
  engine.on('session', (e) => gens.push(e.generation));
  const jobs = [];
  for (let i = 1; i <= 50; i += 1) {
    const value = i / 100;
    jobs.push(
      engine.mutate((s) => ({
        session: setOutputStage(s, 'master', 'eq', { ...defaultOutput().eq, low: value }),
        code: `EQ(${i})`,
      })),
    );
  }
  await Promise.all(jobs);
  const codes = langs[0]
    .commands()
    .filter((c) => c.includes('EQ('))
    .map((c) => Number(/EQ\((\d+)\)/.exec(c)[1]));
  assert.deepEqual(
    codes,
    Array.from({ length: 50 }, (_, i) => i + 1),
  );
  assert.equal(engine.session().outputs.master.eq.low, 0.5);
  assert.equal(gens.length, 50);
  for (let i = 1; i < gens.length; i += 1) assert.ok(gens[i] > gens[i - 1]);
});

test('arrêt brutal du faux scsynth : failed, mutate refusé, session.json identique, restart restaure', async () => {
  const { engine, store, langs } = setup();
  await engine.start();
  await engine.mutate((s) => {
    const r = addSource(s, { name: 'A', firstChannel: 1, width: 2 });
    return { session: r.session, code: 'add' };
  });
  const before = fs.readFileSync(store.file, 'utf8');
  langs[0].crash();
  const st = engine.state();
  assert.equal(st.status, 'failed');
  assert.ok(st.error);
  assert.equal(st.scsynthPid, null);
  await assert.rejects(
    engine.mutate((s) => ({ session: s, code: 'x' })),
    (e) => e.code === 'ENGINE_NOT_RUNNING',
  );
  assert.equal(fs.readFileSync(store.file, 'utf8'), before);
  const state = await engine.restart();
  assert.equal(state.status, 'running');
  assert.equal(engine.session().sources.length, 1);
  assert.equal(langs.length, 2);
  assert.match(langs[1].commands()[0], /~mxAddSource\.\("src-1", 0,/);
});

test('crash pendant restoring : start échoue, état failed', async () => {
  const { engine, langs } = setup({ lang: { holdWhen: () => true }, session: sessionWithSource() });
  const starting = engine.start();
  while (engine.state().status !== 'restoring') await wait(5);
  langs[0].crash();
  await assert.rejects(starting);
  assert.equal(engine.state().status, 'failed');
});

test('stop : running → stopping → stopped, sclang quitté, registre vidé', async () => {
  const { engine, langs, dataDir } = setup();
  await engine.start();
  assert.equal(JSON.parse(fs.readFileSync(path.join(dataDir, 'runtime-processes.json'), 'utf8')).length > 0, true);
  const states = [];
  engine.on('state', (s) => states.push(s.status));
  await engine.stop();
  assert.deepEqual(states, ['stopping', 'stopped']);
  assert.equal(langs[0].quitCalled, true);
  assert.deepEqual(JSON.parse(fs.readFileSync(path.join(dataDir, 'runtime-processes.json'), 'utf8')), []);
  assert.equal(engine.state().scsynthPid, null);
});

test('un scsynth indépendant sur 57110 peut coexister sans être inscrit ni arrêté', async () => {
  const ports = [];
  let inventories = 0;
  const { engine, langs, listener, registry } = setup({
    listProcesses: async () => {
      inventories++;
      return [{ pid: 4242, name: 'scsynth.exe', command: 'scsynth.exe -u 57110' }];
    },
    isAlive: (pid) => pid === 4242,
    killProcess: () => assert.fail('Arrêt d’un processus indépendant'),
    engine: { verifyPorts: async (requested) => ports.push(...requested) },
  });
  assert.equal((await engine.start()).status, 'running');
  assert.deepEqual(ports, [57131, 57130]);
  assert.equal(langs.length, 1);
  assert.equal(listener.started, 1);
  assert.equal(
    registry.entries().some(({ pid }) => pid === 4242),
    false,
  );
  assert.equal((await engine.stop()).status, 'stopped');
  assert.equal(inventories, 0);
  assert.deepEqual(registry.entries(), []);
});

test('restart récupère les processus enregistrés après la disparition de leur service', async () => {
  const processes = [
    { pid: 7101, name: 'sclang.exe', command: '"C:\\SC\\sclang.exe" -u 57131' },
    { pid: 7102, name: 'scsynth.exe', command: '"C:\\SC\\scsynth.exe" -u 57130' },
  ];
  const killed = [];
  const { engine, registry, langs } = setup({
    listProcesses: async (name = 'scsynth.exe') => processes.filter((proc) => proc.name === name),
    isAlive: (pid) => processes.some((proc) => proc.pid === pid),
    killProcess: (pid) => {
      killed.push(pid);
      processes.splice(
        processes.findIndex((proc) => proc.pid === pid),
        1,
      );
    },
  });
  registry.add({ role: 'sclang', pid: 7101, command: 'C:\\SC\\sclang.exe -u 57131', ownerPid: 7100 });
  registry.add({ role: 'scsynth', pid: 7102, command: processes[1].command, ownerPid: 7100 });
  assert.equal((await engine.restart()).status, 'running');
  assert.deepEqual(killed, [7101, 7102]);
  assert.equal(langs.length, 1);
  assert.ok(registry.entries().every(({ pid }) => !killed.includes(pid)));
});

test('start protège les processus SC enregistrés dont le service est encore présent', async () => {
  const scsynth = { pid: 7102, name: 'scsynth.exe', command: 'scsynth.exe -u 57130' };
  const { engine, registry, langs } = setup({
    listProcesses: async () => [scsynth],
    isAlive: (pid) => [7100, 7102].includes(pid),
    killProcess: () => assert.fail('Arrêt du processus appartenant au service actif'),
  });
  registry.add({ role: 'scsynth', ...scsynth, ownerPid: 7100 });
  await assert.rejects(engine.start(), (error) => error.code === 'ENGINE_BUSY' && /7100/.test(error.message));
  assert.equal(langs.length, 0);
});

test('un port OSC occupé est signalé avant le démarrage de TimoxVasio', async (t) => {
  const socket = dgram.createSocket('udp4');
  t.after(() => socket.close());
  await new Promise((resolve, reject) => {
    socket.once('error', reject);
    socket.bind(0, '0.0.0.0', resolve);
  });
  const langPort = socket.address().port;
  let prepared = false;
  const { engine, langs } = setup({
    engine: { verifyPorts: undefined, langPort },
    timoxVasio: {
      prepare: async () => {
        prepared = true;
      },
    },
  });
  await assert.rejects(
    engine.start(),
    (error) => error.code === 'ENGINE_BUSY' && error.message.includes(`Port UDP ${langPort} indisponible`),
  );
  assert.equal(prepared, false);
  assert.equal(langs.length, 0);
});

test('nodeTree décode la réponse /g_queryTree', async () => {
  const flat = [0, 0, 1, 1, 2, 2, -1, 'a', 3, -1, 'mx_x'];
  const { engine } = setup({ lang: { payload: (c) => (c.includes('g_queryTree') ? JSON.stringify(flat) : '') } });
  await engine.start();
  const tree = await engine.nodeTree();
  assert.equal(tree.rootId, 0);
  assert.deepEqual(
    tree.nodes.map((n) => n.nodeId),
    [1, 2, 3],
  );
  assert.equal(tree.nodes[2].synthDef, 'mx_x');
});

test('start sur moteur running est idempotent', async () => {
  const { engine, langs } = setup();
  await engine.start();
  await engine.start();
  assert.equal(langs.length, 1);
});

test('mort de scsynth détectée par la surveillance : failed', async () => {
  let alive = true;
  const { engine } = setup({ isAlive: () => alive, watchIntervalMs: 10 });
  await engine.start();
  alive = false;
  await wait(60);
  assert.equal(engine.state().status, 'failed');
  assert.match(engine.state().error, /scsynth/);
  await assert.rejects(
    engine.mutate((s) => ({ session: s, code: 'x' })),
    (e) => e.code === 'ENGINE_NOT_RUNNING',
  );
});

test('arrêt : scsynth récalcitrant terminé seulement si l’identité correspond', async () => {
  const killed = [];
  let alive = true;
  let listed = [];
  const { engine } = setup({
    isAlive: () => alive,
    killProcess: (pid) => {
      killed.push(pid);
      alive = false;
    },
    listProcesses: async () => listed,
  });
  await engine.start();
  listed = [{ pid: 7003, name: 'scsynth.exe', command: 'scsynth.exe -u 57130' }];
  await engine.stop();
  assert.deepEqual(killed, [7003]);
  assert.equal(engine.state().status, 'stopped');
});

const registryPids = (dataDir) =>
  JSON.parse(fs.readFileSync(path.join(dataDir, 'runtime-processes.json'), 'utf8')).map((e) => e.pid);

test('échec du démarrage après inscription : sclang et scsynth libérés, registre vide', async () => {
  const { engine, langs, listener, dataDir } = setup({ lang: { bootState: () => -1 } });
  await assert.rejects(engine.start(), /pilote audio/);
  assert.equal(engine.state().status, 'failed');
  await wait(20);
  assert.equal(langs[0].quitCalled, true);
  assert.equal(listener.stopped, 1);
  assert.deepEqual(registryPids(dataDir), []);
  const state = await engine.stop();
  assert.equal(state.status, 'stopped');
});

test('scsynth non identifiable : erreur explicite avec PID, aucun processus inconnu n est tué', async () => {
  const killed = [];
  const { engine, langs, dataDir } = setup({
    resolveScsynth: async () => {
      throw new Error('introuvable');
    },
    engine: { resolveAttempts: 1 },
    killProcess: (pid) => killed.push(pid),
    isAlive: () => true,
  });
  await assert.rejects(
    engine.start(),
    (e) => /PID 7002/.test(e.message) && /PID 7001/.test(e.message) && /manuellement/.test(e.message),
  );
  await wait(20);
  assert.deepEqual(killed, []);
  assert.equal(langs[0].quitCalled, true);
  assert.deepEqual(registryPids(dataDir), []);
});

test('démarrage périmé : libère ses ressources, ne change jamais l état', async () => {
  let release;
  const gate = new Promise((r) => {
    release = r;
  });
  let first = true;
  const { engine, langs, listener, dataDir } = setup({
    lang: {
      bootState: () => {
        if (first) {
          first = false;
          return gate;
        }
        return 1;
      },
    },
  });
  const states = [];
  engine.on('state', (s) => states.push(s.status));
  const starting = engine.start();
  while (!langs[0] || !langs[0].calls.some((c) => c.includes('~mxBootState'))) await wait(5);
  langs[0].crash();
  await assert.rejects(starting);
  assert.equal(engine.state().status, 'failed');
  const before = states.length;
  release(1);
  await wait(50);
  assert.equal(engine.state().status, 'failed');
  assert.equal(states.length, before);
  assert.equal(langs[0].commands().length, 0);
  assert.deepEqual(registryPids(dataDir), []);
  assert.ok(listener.stopped >= 1);
});

test('sclang qui ne répond pas pendant le démarrage : délai, état failed', async () => {
  const { engine } = setup({ lang: { bootState: () => new Promise(() => {}) }, engine: { askTimeoutMs: 50 } });
  await assert.rejects(engine.start(), /n'a pas répondu/);
  assert.equal(engine.state().status, 'failed');
});

test('mutate en vol au moment du crash : rejet ENGINE_NOT_RUNNING, aucune validation, fichier inchangé', async () => {
  const { engine, store, langs } = setup({ lang: { holdWhen: (c) => c.includes('HOLD') } });
  await engine.start();
  await engine.mutate((s) => ({ session: s, code: 'noop' }));
  const before = fs.readFileSync(store.file, 'utf8');
  const sessions = [];
  engine.on('session', (e) => sessions.push(e));
  const p = engine.mutate((s) => ({
    session: setOutputStage(s, 'master', 'mix', { ...defaultOutput().mix, volume: 0.1 }),
    code: 'HOLD',
  }));
  await wait(20);
  langs[0].crash();
  await assert.rejects(p, (e) => e.code === 'ENGINE_NOT_RUNNING');
  assert.equal(engine.session().outputs.master.mix.volume, 1);
  assert.equal(fs.readFileSync(store.file, 'utf8'), before);
  assert.equal(sessions.length, 0);
});

test("relais : meter et runtime émis depuis le récepteur OSC, runtime() remis à null à l'arrêt", async () => {
  const { engine, listener } = setup({ session: sessionWithSource() });
  const meters = [];
  const runtimes = [];
  engine.on('meter', (e) => meters.push(e));
  engine.on('runtime', (e) => runtimes.push(e));
  await engine.start();
  assert.equal(engine.runtime(), null);
  listener.emit('message', { address: '/mx/source-meter', args: [1, 0, 0.5, 0.25] });
  listener.emit('message', { address: '/mx/source-meter', args: [1, 42, 0.5, 0.25] });
  listener.emit('message', { address: '/mx/output-meter', args: [1, 2, 0.5, 0.25] });
  listener.emit('message', { address: '/mx/ack', args: [999, 'ok', ''] });
  assert.deepEqual(
    meters.map((m) => m.type),
    ['sourceMeter', 'outputMeter'],
  );
  assert.equal(meters[0].data.sourceId, 'src-1');
  assert.equal(meters[1].data.output, 'cue');
  listener.emit('message', { address: '/mx/runtime', args: [1, 2, 3, 4, 5, 48000, 48000, 64, 256, 10, '', 0.25] });
  assert.equal(runtimes.length, 1);
  assert.equal(runtimes[0].type, 'engineRuntimeChanged');
  assert.equal(engine.runtime().cpuAvg, 1);
  await engine.stop();
  assert.equal(engine.runtime(), null);
});

const runtimeWithAge = (seconds) => ({
  address: '/mx/runtime',
  args: [1, 2, 3, 4, 5, 48000, 48000, 64, 256, 10, '', seconds],
});

test('scsynth muet : trois statuts consécutifs sans réponse depuis plus de 5 s -> failed avec message explicite', async () => {
  const { engine, listener } = setup({ session: sessionWithSource() });
  await engine.start();
  listener.emit('message', runtimeWithAge(6));
  listener.emit('message', runtimeWithAge(7));
  assert.equal(engine.state().status, 'running', 'deux statuts en retard ne suffisent pas');
  listener.emit('message', runtimeWithAge(8));
  const state = engine.state();
  assert.equal(state.status, 'failed');
  assert.match(state.error, /scsynth ne répond plus depuis 8 s/);
  assert.match(state.error, /TimoxVasio/);
  assert.match(state.error, /redémarrer le moteur/i);
});

test('retard isolé (sclang occupé) : un statut à jour remet le compte à zéro', async () => {
  const { engine, listener } = setup({ session: sessionWithSource() });
  await engine.start();
  listener.emit('message', runtimeWithAge(9));
  listener.emit('message', runtimeWithAge(9.5));
  listener.emit('message', runtimeWithAge(0.25));
  listener.emit('message', runtimeWithAge(6));
  listener.emit('message', runtimeWithAge(7));
  assert.equal(engine.state().status, 'running');
  await engine.stop();
});

test('scDir est transmis à la fabrique sclang', async () => {
  const { engine, langs } = setup({ engine: { scDir: 'D:\\SC' } });
  await engine.start();
  assert.equal(langs[0].factoryOptions.scDir, 'D:\\SC');
});

test('échec de démarrage : ApiError SC_COMMAND_FAILED avec la cause audio lue dans la sortie sclang', async () => {
  let alive = true;
  const { engine, langs, dataDir } = setup({
    isAlive: () => alive,
    watchIntervalMs: 10,
    lang: { bootState: () => new Promise(() => {}) },
    engine: { askTimeoutMs: 2000 },
  });
  const started = engine.start();
  await wait(50);
  langs[0].factoryOptions.onOutput(
    'stdout',
    "SC_PortAudioDriver: PortAudio failed at Pa_OpenStream with error: 'Invalid sample rate'\ncould not initialize audio.\n",
  );
  alive = false;
  await assert.rejects(
    started,
    (e) =>
      e.code === 'SC_COMMAND_FAILED' &&
      e.status === 502 &&
      /s'est arrêté/.test(e.message) &&
      /Invalid sample rate/.test(e.message),
  );
  assert.match(engine.state().error, /Invalid sample rate/);
  const log = fs.readFileSync(path.join(dataDir, 'logs', 'sclang.log'), 'utf8');
  assert.match(log, /===== .* démarrage du moteur =====/);
  assert.match(log, /Invalid sample rate/);
});

test('horloge TimoxVasio : jetons de démarrage et EngineState.audioClock', async () => {
  const { engine, langs } = setup({ timoxVasio: fakeTimoxVasio({ sampleRate: 96000, bufferFrames: 512 }) });
  assert.equal(engine.state().audioClock, null);
  const state = await engine.start();
  assert.deepEqual(state.audioClock, { sampleRate: 96000, bufferFrames: 512 });
  assert.match(langs[0].bootSource, /sampleRate = 96000;/);
  assert.match(langs[0].bootSource, /hardwareBufferSize = 512;/);
  await engine.stop();
  assert.equal(engine.state().audioClock, null);
});

test('horloge relue à chaque démarrage', async () => {
  let clock = { sampleRate: 48000, bufferFrames: 256 };
  const { engine, langs } = setup({
    timoxVasio: {
      apiUrl: 'http://x',
      prepare: async () => ({
        audioClock: { ...clock },
        info: {
          apiUrl: 'http://x',
          apiVersion: '2.0',
          hostPid: null,
          launchedByEngine: false,
          physicalDriverId: 'd',
          state: 'running',
        },
      }),
    },
  });
  await engine.start();
  await engine.stop();
  clock = { sampleRate: 44100, bufferFrames: 128 };
  await engine.start();
  assert.match(langs[1].bootSource, /sampleRate = 44100;/);
  assert.deepEqual(engine.state().audioClock, { sampleRate: 44100, bufferFrames: 128 });
});

test('TimoxVasio non prêt : start refusé, aucun sclang lancé, état stopped', async () => {
  const failing = {
    apiUrl: 'http://127.0.0.1:52525',
    prepare: async () => {
      throw new ApiError('TIMOXVASIO_NOT_READY', 409, 'TimoxVasio injoignable : ECONNREFUSED');
    },
  };
  const { engine, langs, listener } = setup({ timoxVasio: failing });
  const states = [];
  engine.on('state', (s) => states.push(s.status));
  await assert.rejects(
    engine.start(),
    (e) => e.code === 'TIMOXVASIO_NOT_READY' && e.status === 409 && /injoignable/.test(e.message),
  );
  assert.equal(langs.length, 0);
  assert.equal(listener.started, 0);
  assert.deepEqual(states, []);
  const state = engine.state();
  assert.equal(state.status, 'stopped');
  assert.equal(state.audioClock, null);
});

test('persisted DSP controls and names refresh metadata without activation; refused DSP does not publish', async () => {
  const updates = [];
  let reject = false;
  const { engine, store } = setup({
    session: sessionWithSource(),
    lang: { failWhen: () => reject },
    timoxVasio: {
      ...fakeTimoxVasio(),
      updateRouting: (session, pid) => {
        assert.deepEqual(store.load(), session);
        updates.push({ session: structuredClone(session), pid });
      },
    },
  });
  await engine.start();
  try {
    await engine.mutate((session) => {
      return { session: setSourceStage(session, session.sources[0].id, 'mix', { volume: 0.4 }, true), code: '1' };
    });
    assert.equal(updates.length, 1);
    assert.equal(updates[0].pid, 7003);
    await engine.mutate((session) => {
      return { session: patchSource(session, session.sources[0].id, { name: 'Renamed' }), code: '' };
    });
    assert.equal(updates.length, 2);
    assert.equal(updates[1].session.sources[0].name, 'Renamed');
    reject = true;
    await assert.rejects(
      engine.mutate((session) => {
        return { session: setSourceStage(session, session.sources[0].id, 'mix', { volume: 0.1 }, true), code: '1' };
      }),
    );
    assert.equal(updates.length, 2);
    assert.equal(store.load().sources[0].processing.mix.volume, 0.4);
  } finally {
    reject = false;
    await engine.stop();
  }
});

test('publication envoyée : seules les routes attendent les buffers ASIO', async (t) => {
  let applied = 0;
  const timoxVasio = Object.assign(new EventEmitter(), fakeTimoxVasio(), {
    routesReady: false,
    publishInputs: async () => {},
    applyRoutes: async () => {
      applied++;
      return { feeds: {} };
    },
  });
  const { engine } = setup({ session: sessionWithSource(), timoxVasio });
  t.after(() => engine.stop());
  await engine.start();
  assert.equal(applied, 0);
  timoxVasio.routesReady = true;
  timoxVasio.emit('routingReady');
  await new Promise(setImmediate);
  assert.equal(applied, 1);
});

test('deux changements de routes en attente ne relisent pas deux fois la dernière session', async (t) => {
  const applied = [];
  let release;
  const first = new Promise((resolve) => (release = resolve));
  const timoxVasio = Object.assign(new EventEmitter(), fakeTimoxVasio(), {
    routesReady: false,
    publishInputs: async () => {},
    applyRoutes: async (session) => {
      applied.push(session.outputDestinations.master);
      if (applied.length === 1) await first;
      return { feeds: {} };
    },
  });
  const { engine } = setup({ session: sessionWithSource(), timoxVasio });
  t.after(() => {
    release();
    return engine.stop();
  });
  await engine.start();
  timoxVasio.routesReady = true;
  timoxVasio.emit('routingReady');
  await new Promise(setImmediate);
  assert.deepEqual(applied, [null]);

  for (const endpoint of ['physical:rme:output:1', 'physical:rme:output:3'])
    await engine.mutate((session) => ({ session: setOutputDestination(session, 'master', endpoint), code: '' }));
  assert.deepEqual(applied, [null]);
  release();
  await new Promise(setImmediate);
  assert.deepEqual(applied, [null, 'physical:rme:output:3']);
});

test('ASIO direct : choix explicite, quatre paires ou écoute unique, sans contacter TimoxVasio', async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'mx-asio-'));
  let outputs = 8;
  let present = true;
  const run = async (action) =>
    action === 'list'
      ? { drivers: present ? ['TimoxVasio', 'USB'] : [] }
      : { inputs: 4, outputs, sampleRate: 48000, bufferFrames: 128 };
  const windowsAudio = new WindowsAudio(dir, run);
  const { engine, langs } = setup({
    engine: { windowsAudio },
    timoxVasio: { prepare: () => assert.fail('Appel TimoxVasio') },
  });
  assert.deepEqual(await engine.audio('list'), { drivers: ['USB'] });
  await engine.audio('select', 'USB', null);
  assert.deepEqual(new WindowsAudio(dir, run).choice, { driver: 'USB', only: null });
  await engine.start();
  assert.match(langs[0].bootSource, /options.device = "ASIO : USB"/);
  assert.match(langs[0].bootSource, /numOutputBusChannels = 8;/);
  assert.match(langs[0].bootSource, /numInputBusChannels = 4;/);
  assert.equal(engine.state().audioBackend, 'asio');
  await assert.rejects(engine.audio('select', null, null), { code: 'ENGINE_BUSY' });
  await engine.stop();
  outputs = 2;
  await assert.rejects(engine.start(), /capacité/);
  await assert.rejects(engine.audio('select', 'USB', null), /Master/);
  for (const only of ['master', 'cue']) {
    await engine.audio('select', 'USB', only);
    await engine.start();
    assert.match(langs.at(-1).bootSource, /numOutputBusChannels = 2;/);
    assert.ok(langs.at(-1).bootSource.includes('~mxOnly = ' + String.fromCharCode(92) + only + ';'));
    await engine.stop();
  }
  present = false;
  await assert.rejects(engine.start(), /non disponible/);
  await engine.audio('select', null, null);
  assert.equal(engine.state().audioBackend, undefined);
});

test('ASIO direct : contrôles des entrées et destinations supplémentaires', async () => {
  const audio = new WindowsAudio(fs.mkdtempSync(path.join(os.tmpdir(), 'mx-asio-')), async (action) =>
    action === 'list' ? { drivers: ['USB'] } : { inputs: 4, outputs: 4, sampleRate: 44100, bufferFrames: 128 },
  );
  await audio.select({ driver: 'USB', only: null });
  assert.throws(() => audio.validate({ sources: [{ name: 'A', inputs: [{ first: 4, width: 2 }] }] }), /entrée 5/);
  assert.throws(
    () =>
      audio.validate({
        sources: [],
        lanes: [{ kind: 'output', outputId: 'cue', destinations: [{ firstChannel: 3 }, { firstChannel: 5 }] }],
      }),
    /5–6/,
  );
});

test('ASIO : annuler une inspection bloquée libère le moteur, sans changer de pilote', async () => {
  const windowsAudio = new WindowsAudio(
    fs.mkdtempSync(path.join(os.tmpdir(), 'mx-probe-')),
    async (action, name, signal) => {
      if (action === 'list') return { drivers: ['Interface'] };
      return new Promise((resolve, reject) =>
        signal.addEventListener('abort', () => reject(new Error('abort')), { once: true }),
      );
    },
  );
  const { engine } = setup({ engine: { windowsAudio } });
  const selecting = engine.audio('select', 'Interface', null);
  await new Promise((resolve) => setImmediate(resolve));
  assert.equal(engine.state().audioSelection.probing, true);
  await engine.audio('cancel');
  await assert.rejects(selecting, /annulée/);
  assert.equal(engine.state().audioSelection.driver, null);
  assert.equal(engine.state().audioSelection.probing, false);
  assert.deepEqual(await engine.audio('list'), { drivers: ['Interface'] });
});

test('ASIO : le délai arrête uniquement le processus de la sonde, pas le panneau constructeur', async () => {
  let closed;
  const windowsAudio = new WindowsAudio(
    fs.mkdtempSync(path.join(os.tmpdir(), 'mx-deadline-')),
    async (action, name, signal) => {
      if (action === 'list') return { drivers: ['Interface'] };
      if (action === 'panel') {
        await wait(120);
        assert.equal(signal.aborted, false);
        return { inputs: 2, outputs: 8, sampleRate: 48000, bufferFrames: 128 };
      }
      const result = promisify(execFile)(process.execPath, ['-e', 'setTimeout(()=>{},30000)'], { signal });
      closed = new Promise((resolve) => result.child.once('close', resolve));
      return result;
    },
    60,
  );
  const { engine } = setup({ engine: { windowsAudio } });
  await assert.rejects(engine.audio('select', 'Interface', null), /sans réponse.*Sonde arrêtée/);
  await closed;
  assert.equal(engine.state().audioSelection.driver, null);
  assert.equal(engine.state().audioSelection.probing, false);
  assert.equal((await engine.audio('panel', 'Interface')).outputs, 8);
});
