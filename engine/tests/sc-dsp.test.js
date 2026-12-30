import test from 'node:test';
import assert from 'node:assert/strict';
import { startHarness } from './helpers/api-harness.js';
import { laneEffects, laneEffect, scDspSheets } from '../src/contract/sc-dsp.js';
import { buildVariant } from '../src/sc/variant-code.js';
import { variantArgs } from '../src/contract/variant-controls.js';
import { canRouteChannels, countsChannels } from '../src/contract/lanes.js';
import { Lanes } from '../src/contract/schemas.js';

test('SC-DSP : chaque fiche décrit les réglages des expressions validées', () => {
  const entries = laneEffects();
  assert.equal(entries.length, 45);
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
    const calls = [...sheet.code.matchAll(/\b([A-Z]\w*\.[aki]r)\(|\.([a-z]\w*)\b/g)]
      .map(([, ugen, method]) => ugen || method)
      .filter((name) => !['value', 'do', 'div', 'odd', 'collect', 'reduce'].includes(name)); // Parcours des sections et canaux à la construction.
    // Réglage qui n'agit que par l'arithmétique de la formule : relié à l'opérateur *, avec sa signature.
    if (sheet.functions.some((f) => f.name === 'AbstractFunction.*')) calls.push('*');
    assert.deepEqual(
      sheet.calls.map((c) => (/\.[aki]r$/.test(c.name) ? c.name : c.name.split('.')[1])).sort(),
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

test('Commandes de couloir : insertion, réglages et préparation de la maquette', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.sourceWithStages({ firstChannel: 1, width: 2 });
  let lane = (await h.call('GET', '/api/lanes')).body.find((l) => l.kind === 'source');
  const path = '/api/lanes/' + lane.id + '/steps';
  let after = lane.steps.find((s) => s.stage === 'eq').id;
  for (const [id, values] of Object.entries({
    volume: { volume: 0.75 },
    digitalFilter: { hz: 2000, rippleDb: 0.05, design: 3 },
    maximizer: { ceilingDb: -2, peakMs: 5 },
  })) {
    const sheet = Object.values(scDspSheets).find((s) => s.id === 'scmixer.' + id);
    const placed = await h.call('POST', path, {
      type: 'processing',
      stage: 'lp',
      variantId: sheet.variantId,
      after,
      revision: lane.revision,
    });
    assert.equal(placed.status, 200, JSON.stringify(placed.body.error));
    lane = placed.body.lane;
    const step = lane.steps.find((s) => s.effectId === sheet.id);
    assert.equal(step.variant.def, sheet.def);
    after = step.id;
    const edited = await h.call('PATCH', path + '/' + step.id, { revision: lane.revision, values });
    assert.equal(edited.status, 200, JSON.stringify(edited.body.error));
    lane = edited.body.lane;
    assert.deepEqual(lane.steps.find((s) => s.id === after).variant.values, values);
  }
  const model = await h.call('POST', '/api/presets', { name: 'Traitements simples', template: 'session' });
  assert.equal(model.status, 201);
  const preview = await h.call('GET', '/api/models/' + model.body.id);
  assert.equal(preview.status, 200);
  for (const id of ['volume', 'digitalFilter', 'maximizer'])
    assert.ok(JSON.stringify(preview.body).includes('scmixer.' + id), id);
});

test('Les fonctions intégrées refusent les corps modifiés et les plages incompatibles', () => {
  for (const id of ['scmixer.digitalFilter', 'scmixer.maximizer']) {
    const v = laneEffect(Object.values(scDspSheets).find((s) => s.id === id).variantId);
    assert.throws(() => buildVariant({ ...v, formula: v.formula.replace('signal,', 'signal ,') }, 2));
    v.controls[0].min = -500;
    assert.throws(() => buildVariant(v, 2));
  }
});

test('Volume seul VST3 : domaine choisi, familles distinctes et valeurs figées sans plafond unitaire', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const sheets = Object.values((await h.call('GET', '/api/parameters')).body.source.lp.scDsp);
  const [volume] = sheets.filter((sheet) => sheet.hostGainMax);
  assert.equal(volume.id, 'scmixer.volume');
  assert.equal(sheets.filter((sheet) => sheet.hostGainMax).length, 1);
  const id = volume.variantId;
  const legacy = laneEffect(id, 'vst3');
  const request = { name: 'Gain libre', template: 'vst3', width: 2 };
  for (const bad of [
    { id, gainMax: 0.99 },
    { id, gainMax: 1e40 },
    { id: 'faust.lowend', gainMax: 8 },
  ]) {
    assert.equal((await h.call('POST', '/api/presets', { ...request, effects: [bad] })).status, 400);
  }
  const created = await h.call('POST', '/api/presets', {
    ...request,
    effects: [id, { id, gainMax: 8 }, { id, gainMax: 64 }],
  });
  assert.equal(created.status, 201, JSON.stringify(created.body));
  const url = '/api/models/' + created.body.id;
  const { body: model } = await h.call('GET', url);
  const steps = model.graph.lanes[0].steps;
  assert.equal(steps[0].variant.def, legacy.def);
  assert.ok(steps.every(({ variant }) => variant.formula === legacy.formula));
  assert.deepEqual(
    steps.map(({ variant }) => variant.controls[0].max),
    [1, 8, 64],
  );
  const ops = model.portable.lanes[0].ops;
  assert.equal(new Set(ops.map((op) => op.family)).size, 3);
  assert.deepEqual(
    ops.map((op) => op.args.mxVar0),
    [1, 1, 1],
  );
  const layout = structuredClone(model.proposal);
  layout.interface.values = Object.fromEntries(ops.map((op, i) => [op.family + '.mxVar0', [1, 8, 64][i]]));
  layout.interface.constants = Object.keys(layout.interface.values);
  const saved = await h.call('PUT', url + '/layout', {
    revision: model.revision,
    layoutRevision: '',
    layout,
    icon: '',
  });
  assert.equal(saved.status, 200, JSON.stringify(saved.body));
  const exported = await h.call('POST', url + '/export', {
    revision: saved.body.revision,
    layoutRevision: saved.body.layoutRevision,
  });
  assert.equal(exported.status, 200, JSON.stringify(exported.body));
  assert.deepEqual(
    exported.body.graph.lanes[0].ops.map((op) => op.args.mxVar0),
    [1, 8, 64],
  );
  assert.equal(laneEffect(id, 'vst3').controls[0].max, 1);
});
