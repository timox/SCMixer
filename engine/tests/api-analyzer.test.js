import test from 'node:test';
import assert from 'node:assert/strict';
import { startHarness } from './helpers/api-harness.js';
import { ANALYZER_BANDS_HZ, ANALYZER_RATE_HZ } from '../src/contract/analyzer.js';

test('analyzer Master : fréquences publiées et cycle start/stop piloté par SuperCollider', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const stopped = await h.call('GET', '/api/analyzer');
  assert.equal(stopped.body.state, 'stopped');
  assert.deepEqual(stopped.body.bandsHz, ANALYZER_BANDS_HZ);
  assert.equal(stopped.body.rateHz, ANALYZER_RATE_HZ);

  assert.equal((await h.call('POST', '/api/analyzer/start', {})).body.state, 'running');
  assert.match(h.langs[0].calls.at(-1), /~mxAnaStart\.\(\[/);
  assert.equal((await h.call('GET', '/api/state')).body.analyzer.state, 'running');
  assert.equal((await h.call('POST', '/api/analyzer/stop', {})).body.state, 'stopped');
  assert.match(h.langs[0].calls.at(-1), /~mxAnaStop\.\(\)/);
});

test('analyzer Master : démarrage refusé si SuperCollider est arrêté', async (t) => {
  const h = await startHarness({ running: false });
  t.after(() => h.close());
  const response = await h.call('POST', '/api/analyzer/start', {});
  assert.equal(response.status, 409);
  assert.equal(response.body.error.code, 'ENGINE_NOT_RUNNING');
});
