import test from 'node:test';
import assert from 'node:assert/strict';
import { startHarness } from './helpers/api-harness.js';
import { laneEffects, laneEffect, scDspSheets } from '../src/contract/sc-dsp.js';
import { buildVariant } from '../src/sc/variant-code.js';
import { variantArgs } from '../src/contract/variant-controls.js';
import { Lanes } from '../src/contract/lanes.js';

test('SC-DSP : chaque fiche décrit les réglages des expressions validées', () => {
  const entries = laneEffects();
  assert.equal(entries.length, 10);
  assert.equal(Object.keys(scDspSheets).length, entries.length);
  for (const { id } of entries) {
    const v = laneEffect(id);
    const info = scDspSheets[v.def];
    assert.equal(info.code, v.formula);
    assert.equal(info.label, v.name);
    assert.ok(v.settings.enabled);
    for (const width of [1, 2, 3]) {
      const code = buildVariant(v, width);
      for (const [index, c] of v.controls.entries()) {
        assert.ok(code.includes('\\mxVar' + index));
        assert.equal(variantArgs(v)['mxVar' + index], c.default);
        assert.equal(info.parameters[index].name, c.name);
        assert.ok(info.parameters[index].help);
      }
    }
  }
});

test('SC-DSP : insertion, valeurs indépendantes et restauration du couloir', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.sourceWithStages({ firstChannel: 1, width: 2 });
  let lane = (await h.call('GET', '/api/lanes')).body.find((l) => l.kind === 'source');
  const offer = lane.library.find((e) => e.label === 'SC-DSP - Sleet DC');
  assert.ok(offer);
  const path = '/api/lanes/' + lane.id + '/steps';
  const after = lane.steps.find((s) => s.stage === 'eq').id;
  for (let i = 0; i < 2; i++) {
    const placed = await h.call('POST', path, {
      type: 'processing',
      stage: offer.stage,
      variantId: offer.variantId,
      after,
      revision: lane.revision,
    });
    assert.equal(placed.status, 200, JSON.stringify(placed.body.error));
    lane = placed.body.lane;
  }
  const [a, b] = lane.steps.filter((s) => s.variantId === offer.variantId);
  const sheets = (await h.call('GET', '/api/parameters')).body.source.lp.scDsp;
  assert.equal(sheets[a.variant.def].calls[0].name, 'LeakDC.ar');
  assert.equal((await h.call('PATCH', path + '/' + a.id, { values: { coef: 2 } })).status, 400);
  const saved = await h.call('PATCH', path + '/' + a.id, { revision: lane.revision, values: { coef: 0.91 } });
  assert.equal(saved.status, 200, JSON.stringify(saved.body.error));
  const restored = Lanes.parse(JSON.parse(JSON.stringify(h.engine.session().lanes))).find((l) => l.id === lane.id);
  assert.equal(restored.steps.find((s) => s.id === a.id).variant.values.coef, 0.91);
  assert.equal(restored.steps.find((s) => s.id === b.id).variant.values, undefined);
  assert.equal(laneEffect(offer.variantId).values, undefined);
});
