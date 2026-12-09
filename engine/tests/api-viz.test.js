import test from 'node:test';
import assert from 'node:assert/strict';
import { once } from 'node:events';
import { WebSocket } from 'ws';
import { startHarness } from './helpers/api-harness.js';
import { VIZ_FRAMES, VIZ_PAIRS } from '../src/contract/viz.js';

test('activation confirmée sur le canal d’état et trames binaires sur le canal dédié', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const created = await h.call('POST', '/api/sources', { name: 'Source', firstChannel: 1, width: 2 });
  const { id } = created.body;
  assert.equal(created.body.vizEnabled, false);
  const path = `/api/sources/${id}/viz`;
  assert.equal((await h.call('PUT', path, { enabled: 'true' })).status, 400);
  assert.equal((await h.call('PUT', '/api/sources/src-999/viz', { enabled: true })).status, 404);
  const ws = new WebSocket(`ws://127.0.0.1:${h.port}/api/ws/viz`);
  const state = new WebSocket(`ws://127.0.0.1:${h.port}/api/ws`);
  t.after(() => {
    ws.terminate();
    state.terminate();
  });
  await Promise.all([once(ws, 'open'), once(state, 'message')]);
  const binary = [];
  ws.on('message', (...event) => binary.push(event));
  const relay = () =>
    h.langs[0].listener.emit('message', {
      address: '/viz',
      args: [id, 1, 0, ...Array(VIZ_FRAMES).fill(0.25)],
    });
  relay();
  const confirmed = once(state, 'message', { signal: AbortSignal.timeout(2000) });
  const enabled = await h.call('PUT', path, { enabled: true });
  assert.equal(enabled.status, 200);
  assert.equal(enabled.body.vizEnabled, true);
  const [event] = await confirmed;
  assert.equal(JSON.parse(event).data.sources[0].vizEnabled, true);
  assert.equal((await h.call('GET', '/api/state')).body.sources[0].vizIndex, enabled.body.vizIndex);
  const frame = once(ws, 'message', { signal: AbortSignal.timeout(2000) });
  relay();
  const [data, isBinary] = await frame;
  assert.equal(isBinary, true);
  assert.equal(data.readUInt16LE(0), enabled.body.vizIndex);
  assert.equal(data.readUInt16LE(4), VIZ_PAIRS);
  assert.equal(data.readFloatLE(6), 0.25);
  assert.equal(binary.length, 1);
  const stopped = await h.call('PUT', path, { enabled: false });
  assert.equal(stopped.body.vizEnabled, false);
  assert.equal(stopped.body.vizIndex, null);
  relay();
  await new Promise((resolve) => setTimeout(resolve, 30));
  assert.equal(binary.length, 1);
});

test('le canal d’onde refuse une origine web externe', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const ws = new WebSocket(`ws://127.0.0.1:${h.port}/api/ws/viz`, { origin: 'https://other.invalid' });
  const [, response] = await once(ws, 'unexpected-response', { signal: AbortSignal.timeout(2000) });
  assert.equal(response.statusCode, 403);
  response.resume();
});
