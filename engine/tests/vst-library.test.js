import test from 'node:test';
import assert from 'node:assert/strict';
import { startHarness } from './helpers/api-harness.js';
import { nativeFaustSheets } from '../src/contract/faust-dsp.js';
import { laneEffects } from '../src/contract/sc-dsp.js';

test('VST3 stéréo : chaque DSP du catalogue est proposé, insérable et portable', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const post = (path, body) => h.call('POST', '/api/' + path, body);
  const base = await post('presets', { name: 'Référence', template: 'vst3', width: 2, effects: ['faust.lowend'] });
  assert.equal(base.status, 201);
  const copy = async () => {
    const result = await post('presets', {
      name: 'Essai',
      template: 'circuitCopy',
      presetId: base.body.id,
    });
    assert.equal(result.status, 201);
    return result.body.id;
  };
  const id = await copy();
  const { body: lanes } = await h.call('GET', '/api/lanes?model=' + id);
  const bus = lanes.find((lane) => lane.kind === 'bus');
  const offers = bus.library.filter((e) => ['processing', 'effect'].includes(e.type));
  const expected = [
    'inputCompressor',
    'output.eq',
    ...laneEffects().map((effect) => effect.id),
    ...Object.values(nativeFaustSheets)
      .filter((effect) => effect.inputs === 2 && effect.outputs === 2)
      .map((effect) => effect.id),
  ];
  assert.deepEqual(offers.map((offer) => offer.selection ?? offer.variantId).sort(), expected.sort());
  for (const offer of offers) {
    const model = await copy();
    const result = await post('lanes/' + bus.id + '/steps?model=' + model, {
      revision: bus.revision,
      type: offer.type,
      ...(offer.selection ? { selection: offer.selection } : { stage: offer.stage, variantId: offer.variantId }),
    });
    assert.equal(result.status, 200, offer.label);
    const graph = await h.call('GET', '/api/models/' + model);
    assert.ok(graph.body.portable?.defs?.length, offer.label);
  }
});
