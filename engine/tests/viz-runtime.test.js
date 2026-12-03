import test from 'node:test';
import assert from 'node:assert/strict';
import { startHarness } from './helpers/api-harness.js';

test('la télémétrie suit uniquement les sources confirmées et disparaît à leur suppression', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const created = await h.call('POST', '/api/sources', { name: 'Source', firstChannel: 1, width: 2 });
  const { id } = created.body;
  assert.equal(created.status, 201);
  const events = [];
  h.engine.on('viz', (event) => events.push(event));
  const message = { address: '/viz', args: [id, 0, 0] };
  const relay = () => h.langs[0].listener.emit('message', message);
  relay();
  assert.equal(events.length, 0);

  await Promise.all([h.engine.setSourceViz(id, true), h.engine.setSourceViz(id, true)]);
  assert.equal(h.engine.vizIndex(id), 0);
  relay();
  assert.deepEqual(events, [{ index: 0, tap: 0, phase: 0, args: message.args }]);
  assert.equal(h.langs[0].commands().filter((command) => command.includes('~mxSetViz')).length, 1);
  assert.equal('vizEnabled' in h.store.load().sources[0], false);

  await h.engine.setSourceViz(id, false);
  relay();
  assert.equal(events.length, 1);
  await h.engine.setSourceViz(id, true);
  assert.equal(h.engine.vizIndex(id), 1);
  assert.equal((await h.call('DELETE', `/api/sources/${id}`)).status, 204);
  relay();
  assert.equal(events.length, 1);
  assert.equal(h.engine.vizIndex(id), null);
});
