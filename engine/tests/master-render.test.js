import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { EventEmitter } from 'node:events';
import {
  MasterRenderer,
  masterRenderCode,
  nrtArguments,
  parseRenderReply,
  renderFileName,
} from '../src/runtime/master-render.js';
import { startHarness } from './helpers/api-harness.js';

const REPLY = 'ok|12.5|1024|10|1024|64|8192|1024|64|48000';

/** Faux scsynth -N : écrit le fichier de sortie, puis se termine quand le test le décide. */
function fakeSpawn() {
  const calls = [];
  const spawn = (executable, args) => {
    const child = new EventEmitter();
    child.stdout = new EventEmitter();
    child.stderr = new EventEmitter();
    child.killed = false;
    child.kill = () => {
      child.killed = true;
      setImmediate(() => child.emit('exit', null));
    };
    const output = args.at(-4);
    fs.writeFileSync(output, Buffer.alloc(44 + 48000 * 6));
    calls.push({ executable, args, child, output });
    return child;
  };
  return { spawn, calls };
}

const until = async (fn) => {
  for (let i = 0; i < 200 && !fn(); i += 1) await new Promise((r) => setTimeout(r, 10));
};

test('rendu : réponse sclang décodée, arguments de scsynth -N, nom du fichier', () => {
  const plan = parseRenderReply(REPLY);
  assert.deepEqual(plan, {
    seconds: 12.5,
    buses: 1024,
    firstPrivateBus: 10,
    buffers: 1024,
    wires: 64,
    memory: 8192,
    nodes: 1024,
    blockSize: 64,
    sampleRate: 48000,
  });
  assert.throws(() => parseRenderReply('ok|1|2'), { code: 'SC_COMMAND_FAILED' });
  const args = nrtArguments(plan, 'score.osc', 'out.wav.part', 'int24');
  // Entrées muettes jusqu'au premier bus privé, 2 sorties : les numéros de bus restent ceux du direct.
  assert.deepEqual(args.slice(0, 4), ['-i', '8', '-o', '2']);
  assert.deepEqual(args.slice(-7), ['-N', 'score.osc', '_', 'out.wav.part', '48000', 'WAV', 'int24']);
  assert.equal(renderFileName(new Date(2026, 11, 16, 9, 5, 3)), '2026-12-16_09-05-03_rendu-master.wav');
  assert.match(
    masterRenderCode('C:\\sc', 'C:\\t\\m.osc', null, 5),
    /"C:\/sc\/master-render.scd"\.load\.value\("C:\/t\/m.osc", nil, 5\)/,
  );
});

test('rendu : calcul, progression, fichier final, puis annulation', async (t) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'render-test-'));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const { spawn, calls } = fakeSpawn();
  const builds = [];
  const renderer = new MasterRenderer({
    build: async (score, duration, tail) => {
      builds.push([duration, tail]);
      return REPLY;
    },
    dir,
    executable: 'scsynth',
    spawn,
    clock: () => new Date(2026, 11, 16, 9, 0, 0),
    tickMs: 5,
  });
  const states = [];
  renderer.on('changed', (s) => states.push(s.state));
  const started = await renderer.start({ sampleFormat: 'int24', tailSeconds: 5, durationSeconds: null });
  assert.equal(started.state, 'rendering');
  assert.equal(started.seconds, 12.5);
  assert.ok(renderer.active());
  assert.deepEqual(builds, [[null, 5]]);
  await assert.rejects(renderer.start({ sampleFormat: 'int24', tailSeconds: 5 }), { code: 'RENDER_ACTIVE' });
  await until(() => renderer.state().renderedSeconds > 0);
  assert.ok(renderer.state().progress > 0 && renderer.state().progress < 1);
  calls[0].child.emit('exit', 0);
  await until(() => renderer.state().state === 'done');
  const file = path.join(dir, '2026-12-16_09-00-00_rendu-master.wav');
  assert.equal(renderer.state().file, file);
  assert.equal(renderer.state().progress, 1);
  assert.ok(fs.existsSync(file));
  assert.ok(!fs.existsSync(file + '.part'));
  assert.deepEqual(states.slice(0, 2), ['preparing', 'rendering']);

  await renderer.start({ sampleFormat: 'float', tailSeconds: 0, durationSeconds: 30 });
  renderer.cancel();
  await until(() => renderer.state().state === 'cancelled');
  assert.ok(calls[1].child.killed);
  assert.ok(!fs.existsSync(calls[1].output));
  assert.throws(() => renderer.cancel(), { code: 'RENDER_STATE' });
});

test('rendu : partition refusée par sclang, puis échec de scsynth', async (t) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'render-test-'));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const { spawn, calls } = fakeSpawn();
  let reply = Promise.reject(Object.assign(new Error('plug-ins VST3'), { code: 'SC_COMMAND_FAILED' }));
  reply.catch(() => {});
  const renderer = new MasterRenderer({ build: () => reply, dir, executable: 'scsynth', spawn });
  await assert.rejects(renderer.start({ sampleFormat: 'int16', tailSeconds: 1 }), /VST3/);
  assert.equal(renderer.state().state, 'failed');
  assert.equal(calls.length, 0);
  reply = Promise.resolve(REPLY);
  await renderer.start({ sampleFormat: 'int16', tailSeconds: 1 });
  calls[0].child.stderr.emit('data', 'ERROR: Could not open score\n');
  calls[0].child.emit('exit', 1);
  await until(() => renderer.state().state === 'failed');
  assert.match(renderer.state().error, /Could not open score/);
  assert.ok(!fs.existsSync(calls[0].output));
});

test('API rendu : validation, moteur arrêté, verrou pendant le calcul', async (t) => {
  const h = await startHarness({ running: false });
  t.after(() => h.close());
  const state = await h.call('GET', '/api/render');
  assert.equal(state.body.state, 'idle');
  assert.equal(state.body.limits.tailSeconds.max, 60);
  assert.equal((await h.call('POST', '/api/render/start', { sampleFormat: 'int24' })).status, 400);
  assert.equal((await h.call('POST', '/api/render/start', { sampleFormat: 'int24', tailSeconds: 61 })).status, 400);
  const stopped = await h.call('POST', '/api/render/start', { sampleFormat: 'int24', tailSeconds: 5 });
  assert.equal(stopped.status, 409);
  assert.equal(stopped.body.error.code, 'ENGINE_NOT_RUNNING');
  // Pendant un rendu, seules les lectures et l'annulation passent.
  h.engine.masterRender.active = () => true;
  const locked = await h.call('POST', '/api/engine/start');
  assert.equal(locked.status, 409);
  assert.equal(locked.body.error.code, 'RENDER_ACTIVE');
  assert.equal((await h.call('GET', '/api/state')).status, 200);
  const cancel = await h.call('POST', '/api/render/cancel', {});
  assert.equal(cancel.body.error.code, 'RENDER_STATE');
});
