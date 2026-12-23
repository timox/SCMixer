import test from 'node:test';
import assert from 'node:assert/strict';
import { startHarness } from './helpers/api-harness.js';
import { laneEffects, laneEffect, scDspSheets } from '../src/contract/sc-dsp.js';
import { buildVariant } from '../src/sc/variant-code.js';
import { variantArgs } from '../src/contract/variant-controls.js';
import { portableModel } from '../src/session/portable.js';
import { Lanes, canRouteChannels, countsChannels } from '../src/contract/lanes.js';

test('SC-DSP : chaque fiche décrit les réglages des expressions validées', () => {
  const entries = laneEffects();
  assert.equal(entries.length, 41);
  assert.equal(new Set(entries.map((e) => e.id)).size, entries.length);
  assert.equal(Object.keys(scDspSheets).length, entries.length);
  for (const { id } of entries) {
    const v = laneEffect(id);
    const info = scDspSheets[v.def];
    assert.equal(info.code, v.formula);
    assert.equal(info.label, v.name);
    assert.ok(v.settings.enabled);
    for (const width of [1, 2, 3, 4]) {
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

for (const width of [1, 3]) {
  test('SC-DSP : bibliothèque et insertion sur ' + width + ' canal(aux)', async (t) => {
    const h = await startHarness();
    t.after(() => h.close());
    await h.sourceWithStages({ firstChannel: 1, width });
    const lane = (await h.call('GET', '/api/lanes')).body.find((l) => l.kind === 'source');
    assert.equal(lane.width, width);
    const offers = lane.library.filter((e) => e.label.startsWith('SC-DSP - '));
    assert.deepEqual(
      offers.map((o) => o.variantId).sort(),
      laneEffects()
        .map((e) => e.id)
        .sort(),
    );
    const offer = offers[0];
    const result = await h.call('POST', '/api/lanes/' + lane.id + '/steps', {
      type: 'processing',
      stage: offer.stage,
      variantId: offer.variantId,
      after: lane.steps.find((s) => s.stage === 'eq').id,
      revision: lane.revision,
    });
    assert.equal(result.status, 200, JSON.stringify(result.body.error));
    assert.ok(result.body.lane.steps.some((s) => s.variantId === offer.variantId));
  });
}

test('SC-DSP : chaque appel de la formule publie une signature, une classe et les arguments associés', () => {
  for (const sheet of Object.values(scDspSheets)) {
    const calls = [...sheet.code.matchAll(/\b([A-Z]\w*\.ar)\(|\.([a-z]\w*)\b/g)].map(
      ([, ugen, method]) => ugen || method,
    );
    // Réglage qui n'agit que par l'arithmétique de la formule : relié à l'opérateur *, avec sa signature.
    if (sheet.functions.some((f) => f.name === 'AbstractFunction.*')) calls.push('*');
    assert.deepEqual(
      sheet.calls.map((c) => (c.name.endsWith('.ar') ? c.name : c.name.split('.')[1])).sort(),
      [...new Set(calls)].sort(),
      sheet.id,
    );
    for (const call of sheet.calls) {
      assert.equal(call.doc, call.name.split('.')[0]);
      const group = sheet.functions.find((g) => g.name === call.name);
      assert.deepEqual(
        group.parameters.filter((p) => p.name !== 'this').map((p) => p.name),
        call.arguments,
        call.name,
      );
      for (const p of group.parameters)
        for (const key of p.controls)
          assert.ok(
            sheet.parameters.some((field) => field.name === key),
            key,
          );
    }
  }
});

test('SC-DSP : une copie reste privée jusqu’à publication, sans altérer la fiche d’origine', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const sheet = Object.values(scDspSheets).find((s) => s.id === 'sleet.shaper');
  const path = '/api/processing-variants';
  const create = await h.call('POST', path, { variantId: sheet.variantId });
  assert.equal(create.status, 201, JSON.stringify(create.body.error));
  const copy = create.body;
  assert.equal(copy.originEffectId, sheet.variantId);
  assert.notEqual(copy.id, sheet.variantId);
  assert.equal(copy.formula, sheet.code);
  assert.deepEqual(copy.controls, laneEffect(sheet.variantId).controls);
  assert.ok(!copy.published);
  const edit = (changes) => h.call('PATCH', path + '/' + copy.id, changes);
  assert.equal((await edit({ published: true, name: 'Mon Shaper' })).body.published, true);
  assert.deepEqual(copy.documentation.calls, sheet.calls);
  const modified = await edit({ formula: 'LPF.ar(dry, (shape * 3000) + 60).tanh' });
  assert.equal(modified.status, 200, JSON.stringify(modified.body.error));
  assert.deepEqual(
    modified.body.documentation.calls.map((c) => c.name),
    ['LPF.ar', 'AbstractFunction.tanh'],
  );
  assert.deepEqual(modified.body.documentation.functions[0].parameters[1].controls, ['shape']);
  const restored = await edit({ formula: copy.formula, controls: copy.controls });
  assert.deepEqual(restored.body.documentation, copy.documentation);
  const list = await h.call('GET', path + '?scope=source&stage=lp');
  assert.deepEqual(
    list.body.filter((v) => v.published).map((v) => v.name),
    ['Mon Shaper'],
  );
  const other = await h.call('POST', path, { variantId: copy.id });
  assert.ok(!other.body.published);
  assert.equal(other.body.originEffectId, sheet.variantId);
  assert.equal((await edit({ published: false })).body.published, false);
  const lane = (await h.call('GET', '/api/lanes')).body[0];
  assert.equal(lane.library.find((o) => o.variantId === copy.id).category, sheet.category);
  assert.equal((await h.call('PATCH', path + '/' + sheet.variantId, { published: true })).status, 404);
});

test('fiche publiée : une copie native conserve les réglages de coupure, gain et décalage', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const path = '/api/processing-variants';
  const copy = await h.call('POST', path, { variantId: 'native-source-lp-LPF' });
  const published = await h.call('PATCH', path + '/' + copy.body.id, { published: true });
  const group = published.body.documentation.functions.find((g) => g.name === 'LPF.ar');
  assert.deepEqual(
    group.parameters.map((p) => p.controls),
    [[], ['freq', 'minHz', 'maxHz'], ['mul'], ['add']],
  );
});

test('SC-DSP : un effet qui dépend du nombre de voies s’applique à tout le couloir', () => {
  const lane = { kind: 'source' };
  for (const id of ['scmixer.width', 'scmixer.chorus', 'scmixer.autopan']) {
    const sheet = Object.values(scDspSheets).find((s) => s.id === id);
    const step = { type: 'processing', stage: 'lp', variant: laneEffect(sheet.variantId) };
    assert.ok(countsChannels(step), id);
    assert.equal(canRouteChannels(lane, step), false, id);
  }
  const tremolo = Object.values(scDspSheets).find((s) => s.id === 'scmixer.tremolo');
  assert.equal(countsChannels({ variant: laneEffect(tremolo.variantId) }), false);
});

test('SC-DSP : la détection des voies suit le découpage du validateur (espaces autour du point)', () => {
  assert.ok(countsChannels({ variant: { formula: 'input.asArray. mean + input' } }));
  assert.ok(countsChannels({ variant: { formula: 'input.asArray .size' } }));
});

test('Mix 3 : les cinq profils s’insèrent en tranche et sur le Master, et la maquette portable les accepte', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const profiles = Object.values(scDspSheets).filter((s) => s.id.startsWith('mix.'));
  assert.deepEqual(
    profiles.map((s) => s.id),
    ['mix.warmchannel', 'mix.warmmaster', 'mix.orbitmanual', 'mix.orbitweb', 'mix.cr1604'],
  );
  const names = ['bassDb', 'midDb', 'trebleDb', 'hpHz', 'lpHz', 'outDb'];
  const insert = async (find, sheet) => {
    const lane = (await h.call('GET', '/api/lanes')).body.find(find);
    const offer = lane.library.find((e) => e.variantId === sheet.variantId);
    const placed = await h.call('POST', '/api/lanes/' + lane.id + '/steps', {
      type: 'processing',
      stage: offer.stage,
      variantId: offer.variantId,
      after: lane.steps[0].id,
      revision: lane.revision,
    });
    assert.equal(placed.status, 200, JSON.stringify(placed.body.error));
  };
  for (const [i, sheet] of profiles.entries()) {
    const created = await h.call('POST', '/api/sources', { firstChannel: 2 * i + 1, width: 2 });
    const id = created.body.id ?? created.body.source?.id;
    await insert((l) => l.sourceId === id, sheet);
  }
  await insert((l) => l.outputId === 'master', profiles[1]);
  const session = h.engine.session();
  const { graph, bricks } = portableModel({ content: { ...session, outputDestinations: {} } });
  for (const sheet of profiles) {
    const family = bricks.find((b) => b.name === sheet.label);
    assert.deepEqual(
      family.params.map((p) => p.name),
      ['Actif', ...names],
    );
    const op = graph.lanes.flatMap((l) => l.ops).find((o) => o.family === family.id);
    assert.deepEqual(
      op.controls.map((c) => [c.label, c.min, c.max]),
      sheet.parameters.map((p) => [p.name, p.min, p.max]),
    );
    assert.equal(graph.defs[op.def].variant.formula, sheet.code);
  }
  const master = graph.lanes.find((l) => l.outputId === 'master');
  assert.ok(master.ops.some((o) => o.familyName === profiles[1].label));
});

test('formule : lag exige une durée et publie sa signature', () => {
  const sheet = Object.values(scDspSheets).find((s) => s.id === 'mix.cr1604');
  const entry = laneEffect(sheet.variantId);
  const lag = sheet.functions.find((f) => f.name === 'UGen.lag');
  assert.deepEqual(
    lag.parameters.map((p) => p.name),
    ['this', 't1', 't2'],
  );
  assert.throws(() => buildVariant({ ...entry, formula: entry.formula.replace('.lag(0.083)', '.lag') }, 2), /lag/);
});
