import test from 'node:test';
import assert from 'node:assert/strict';
import { startHarness } from './helpers/api-harness.js';

test('tempo : validation des canaux, horloge unique, relais et arrêt explicite ou PANIC', async (t) => {
  const h = await startHarness({
    lang: {
      reply: (code) =>
        code.includes('~mxBeatPorts.')
          ? 'A\nB'
          : code.includes('~mxBeatStart.') || code.includes('~mxBeatConfirm.')
            ? 'ok'
            : undefined,
    },
  });
  t.after(() => h.close());
  const api = '/api/lanes/beat',
    set = (body) => h.call('PUT', api, body);
  assert.deepEqual((await h.call('GET', api)).body.ports, ['A', 'B']);
  const config = { mode: 'publish', port: 1, loss: 'pause', point: 'lane-master@entry#1:2' };
  for (const invalid of [
    { mode: 'bad' },
    { loss: undefined },
    { point: 'lane-master@entry#2:2' },
    { point: 'lane-master@entry' },
    { port: 0.5 },
  ])
    assert.equal((await set({ ...config, ...invalid })).status, 400);
  const started = await set(config);
  assert.equal(started.status, 200, JSON.stringify(started.body));
  const lang = h.langs.at(-1);
  assert.ok(lang.commands().at(-1).includes('\\publish,1,false'));
  assert.equal((await set(config)).status, 409);
  const frames = [];
  h.engine.on('meter', (e) => {
    if (e.type === 'laneBeat') frames.push(e.data);
  });
  const send = () => lang.listener.emit('message', { address: '/mx/beat', args: [config.point, 120, 2, 1, 1, 0, 1] });
  send();
  assert.equal(frames[0].bpm, 120);
  const grid = { mode: 'grid', a: 120, b: 2120, count: 4 };
  assert.equal((await set({ ...grid, b: 120 })).status, 400);
  assert.equal((await set(grid)).status, 200);
  assert.ok(lang.commands().at(-1).includes('~mxBeatConfirm.(120,2120,4)'));
  assert.equal(frames[0].peers, 2);
  assert.equal((await set({ mode: 'off' })).status, 200);
  send();
  assert.deepEqual(frames.at(-1), { mode: 'off' });
  assert.equal((await set({ ...config, mode: 'follow' })).status, 200);
  assert.equal((await set(grid)).status, 409);
  assert.equal((await h.call('POST', '/api/processing/panic', { enabled: true })).status, 200);
  assert.deepEqual(frames.at(-1), { mode: 'off' });
  assert.equal((await set(config)).status, 409);
});
