import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { startHarness } from './helpers/api-harness.js';
import { evaluate } from '../src/contract/curve-response.mjs';

// Relevé du CurveMath Qt 6.12 au commit b30fb98, avant le portage des formules.
const cases = JSON.parse(readFileSync(new URL('./fixtures/curve-reference.json', import.meta.url), 'utf8'));
for (const {label, method, args, expected} of cases) {
  test('courbe de référence Qt : ' + label, () => {
    const actual = evaluate(method, args);
    assert.equal(actual.length, expected.length);
    for (let i = 0; i < expected.length; ++i) {
      assert.deepEqual(Object.keys(actual[i]).sort(), Object.keys(expected[i]).sort());
      for (const [key, value] of Object.entries(expected[i])) {
        const error = Math.abs(actual[i][key] - value);
        assert.ok(error < 1e-6, label + ' point ' + i + ', ' + key + ' : écart ' + error);
      }
    }
  });
}

test('routes de courbes : les points proviennent de la cible demandée et une lecture conserve la session', async t => {
  const h = await startHarness();
  t.after(() => h.close());
  const created = await h.call('POST', '/api/sources', {name:'Test de courbe', firstChannel:1, width:2});
  assert.equal(created.status, 201);
  const base = '/api/sources/' + created.body.id + '/processing-graph/response';
  const state = structuredClone(h.engine.session());
  const flat = await h.call('GET', base + '?stage=inputCompressor&points=13');
  assert.equal(flat.status, 200);
  assert.equal(flat.body.graph, 'compressorCurve');
  assert.equal(flat.body.points.length, 13);
  assert.equal((await h.call('GET', base + '?stage=missing')).status, 404);
  assert.equal((await h.call('GET', base + '?stage=constructor')).status, 404);
  for (const n of ['1','2.1','2049','abc']) assert.equal((await h.call('GET', base+'?stage=eq&points='+n)).status, 400);
  for (const band of ['low', 'mid', 'high']) {
    const response = await h.call('GET', base + '?stage=bandCompressor%2F' + band + '&points=7');
    assert.equal(response.status, 200);
    assert.deepEqual(response.body.points, evaluate('compressorCurve', [
      state.sources.find(source => source.id === created.body.id).processing.bandCompressor[band],
      flat.body.points[0].inDb, flat.body.points.at(-1).inDb, 7,
    ]));
  }
  for (const stage of ['bandCompressor/crossover', 'bandCompressor/low/extra', 'bandCompressor/constructor', 'eq/low']) {
    assert.equal((await h.call('GET', base + '?stage=' + encodeURIComponent(stage))).status, 404);
  }
  const unsupported = await h.call('GET', base+'?stage=smoothing');
  assert.deepEqual(unsupported.body, {stage:'smoothing', graph:null, points:[]});
  for (const target of ['master','cue']) {
    const response = await h.call('GET','/api/outputs/'+target+'/processing-graph/response?stage=limiter&points=7');
    assert.equal(response.status,200);
    assert.equal(response.body.points.length,7);
  }
  assert.deepEqual(h.engine.session(), state);
});
