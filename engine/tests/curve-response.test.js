import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { startHarness } from './helpers/api-harness.js';
import { stageResponse } from '../src/api/routes/curve-response.js';
import { evaluate } from '../src/contract/curve-response.mjs';

// Relevé du CurveMath Qt 6.12 au commit b30fb98, avant le portage des formules.
const cases = JSON.parse(readFileSync(new URL('./fixtures/curve-reference.json', import.meta.url), 'utf8'));
for (const { label, method, args, expected } of cases) {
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

test('routes de courbes : les points proviennent de la cible demandée et une lecture conserve la session', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const created = await h.call('POST', '/api/sources', { name: 'Test de courbe', firstChannel: 1, width: 2 });
  assert.equal(created.status, 201);
  const base = '/api/sources/' + created.body.id + '/processing-graph/response';
  const state = structuredClone(h.engine.session());
  const flat = await h.call('GET', base + '?stage=inputCompressor&points=13');
  assert.equal(flat.status, 200);
  assert.equal(flat.body.graph, 'compressorCurve');
  assert.equal(flat.body.points.length, 13);
  assert.equal((await h.call('GET', base + '?stage=missing')).status, 404);
  assert.equal((await h.call('GET', base + '?stage=constructor')).status, 404);
  for (const n of ['1', '2.1', '2049', 'abc'])
    assert.equal((await h.call('GET', base + '?stage=eq&points=' + n)).status, 400);
  for (const band of ['low', 'mid', 'high']) {
    const response = await h.call('GET', base + '?stage=bandCompressor%2F' + band + '&points=7');
    assert.equal(response.status, 200);
    assert.deepEqual(
      response.body.points,
      evaluate('compressorCurve', [
        state.sources.find((source) => source.id === created.body.id).processing.bandCompressor[band],
        flat.body.points[0].inDb,
        flat.body.points.at(-1).inDb,
        7,
      ]),
    );
  }
  for (const stage of [
    'bandCompressor/crossover',
    'bandCompressor/low/extra',
    'bandCompressor/constructor',
    'eq/low',
  ]) {
    assert.equal((await h.call('GET', base + '?stage=' + encodeURIComponent(stage))).status, 404);
  }
  const unsupported = await h.call('GET', base + '?stage=smoothing');
  assert.deepEqual(unsupported.body, { stage: 'smoothing', graph: null, points: [] });
  for (const target of ['master', 'cue']) {
    const response = await h.call(
      'GET',
      '/api/outputs/' + target + '/processing-graph/response?stage=limiter&points=7',
    );
    assert.equal(response.status, 200);
    assert.equal(response.body.points.length, 7);
  }
  assert.deepEqual(h.engine.session(), state);
});

test('filtres combinés : seul le tracé connu subsiste en présence d’une variante active', () => {
  const engine = { runtime: () => ({ sampleRateActual: 48000 }) };
  const processing = { hp: { enabled: true, model: 'HPF', freq: 0.3 }, lp: { enabled: false } };
  const query = { stage: 'filters', points: '7' };
  const native = stageResponse(query, 'source', processing, {}, engine);
  assert.equal(native.points.length, 7);
  assert.ok(native.points.every((row) => Number.isFinite(row.db) && row.db === row.hpDb));
  const custom = stageResponse(query, 'source', processing, { hp: { id: 'custom' } }, engine);
  assert.ok(custom.points.every((row) => row.lpDb === 0 && !('hpDb' in row) && !('db' in row)));
});
test('réponse cumulée Master : le passe-haut latéral ne change que les côtés', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const output = structuredClone(h.engine.session().outputs.master);
  output.sideHpf = { ...output.sideHpf, enabled: true, hz: 800 };
  const clock = { runtime: () => ({ sampleRateActual: 48000 }) };
  const read = (stage) => stageResponse({ stage, points: '17' }, 'output', output, {}, clock).points;
  const combined = read(undefined);
  const equalizer = read('eq'),
    common = read('infraHpf'),
    side = read('sideHpf');
  assert.equal(combined.length, 17);
  for (const [i, row] of combined.entries()) {
    assert.equal(row.hz, equalizer[i].hz);
    assert.equal(row.db, Math.max(-120, equalizer[i].db + common[i].db));
    assert.equal(row.sideDb, Math.max(-120, row.db + side[i].db));
  }
  assert.ok(combined[0].sideDb < combined[0].db);
  const route = await h.call('GET', '/api/outputs/master/processing-graph/response?points=17');
  assert.equal(route.status, 200);
  assert.equal(route.body.stage, null);
  assert.equal(route.body.graph, 'chainResponse');
});
test('les routes HTTP et l’aperçu utilisent les mêmes unités, plages et points pour chaque famille', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const created = await h.call('POST', '/api/sources', { name: 'Parité', firstChannel: 1, width: 2 });
  const session = h.engine.session();
  const catalog = (await h.call('GET', '/api/parameters')).body;
  const source = session.sources.find((entry) => entry.id === created.body.id).processing;
  const master = session.outputs.master;
  const originals = { runtime: h.engine.runtime };
  t.after(() => Object.assign(h.engine, originals));
  h.engine.runtime = () => ({ sampleRateActual: 48000 });
  const count = 13;
  const field = (scope, stage, key) => catalog[scope][stage].fields.find((f) => f.key === key);
  const threshold = field('source', 'inputCompressor', 'thresholdDb');
  const ceiling = field('output', 'limiter', 'ceilingDb');
  const lo = field('output', 'clipper', 'lo'),
    hi = field('output', 'clipper', 'hi');
  const withModel = (key) =>
    Object.assign({}, source[key], {
      response: catalog.source[key].synthDefs.find((m) => m.id === source[key].model).response,
    });
  const targets = [
    ['source', 'eq', 'eqResponse', [source.eq, 48000, count]],
    ['source', 'filters', 'filterResponse', [withModel('hp'), withModel('lp'), 48000, count]],
    ['source', 'bandCompressor', 'crossoverResponse', [source.bandCompressor.crossover, 48000, count]],
    ['source', 'inputCompressor', 'compressorCurve', [source.inputCompressor, threshold.min, threshold.max, count]],
    ['output', 'infraHpf', 'highPassResponse', [master.infraHpf, 48000, count]],
    ['output', 'limiter', 'limiterCurve', [master.limiter, ceiling.min, ceiling.max + 12, count]],
    ['output', 'clipper', 'clipperCurve', [master.clipper, Math.min(lo.min, hi.min), Math.max(lo.max, hi.max), count]],
  ];
  for (const [scope, stage, method, args] of targets) {
    const target = scope === 'source' ? 'sources/' + created.body.id : 'outputs/master';
    const result = await h.call(
      'GET',
      '/api/' + target + '/processing-graph/response?stage=' + stage + '&points=' + count,
    );
    assert.equal(result.status, 200);
    assert.deepEqual(result.body.points, evaluate(method, args), stage);
    assert.equal(result.body.points.length, count);
  }
});

test('points de l’EQ : passe-haut, passe-bas raide et plateaux suivent les formules de ~mxEqPointCoefs', () => {
  const neutral = { low: 0.5, mid: 0.5, high: 0.5, rangeDb: 12, lowFreq: 80, lowRs: 1, midFreq: 1000, midRq: 1 };
  Object.assign(neutral, { highFreq: 8000, highRs: 1, band1Enabled: true, band1Freq: 1000, band1Q: Math.SQRT1_2 });
  const at = (eq, hz) => {
    const rows = evaluate('eqResponse', [{ ...neutral, ...eq }, 48000, 301]);
    return rows.reduce((best, row) => (Math.abs(row.hz - hz) < Math.abs(best.hz - hz) ? row : best));
  };
  // Grille logarithmique 20 Hz–20 kHz sur 301 points : 1 000 Hz tombe exactement au point 200.
  assert.ok(Math.abs(at({ band1HighPass: true }, 1000).band1 + 3.01) < 0.05);
  assert.ok(at({ band1HighPass: true }, 100).band1 < -38);
  assert.ok(Math.abs(at({ band1LowPass: true, band1Steep: true }, 1000).band1 + 3.01) < 0.05);
  assert.ok(at({ band1LowPass: true, band1Steep: true }, 10000).band1 < -78);
  assert.ok(Math.abs(at({ band1LowShelf: true, band1Gain: -9, band1Q: 1 }, 20).band1 + 9) < 0.1);
  assert.ok(Math.abs(at({ band1HighShelf: true, band1Gain: 6, band1Q: 1 }, 20000).band1 - 6) < 0.1);
  assert.ok(Math.abs(at({ band1HighShelf: true, band1Gain: 6, band1Q: 1 }, 1000).band1 - 3) < 0.05);
});

test('points de l’EQ : un plateau à pente extrême reste stable (pôles dans le cercle unité)', () => {
  const eq = { low: 0.5, mid: 0.5, high: 0.5, rangeDb: 12, lowFreq: 80, lowRs: 1, midFreq: 1000, midRq: 1 };
  Object.assign(eq, { highFreq: 8000, highRs: 1, band1Enabled: true, band1Freq: 1000, band1LowShelf: true });
  Object.assign(eq, { band1Gain: 12, band1Q: 10 });
  const rows = evaluate('eqResponse', [eq, 48000, 301]);
  assert.ok(
    rows.every((row) => Number.isFinite(row.band1) && row.band1 < 40),
    'pas de pic infini',
  );
  assert.ok(Math.abs(rows[0].band1 - 12) < 0.2);
});
