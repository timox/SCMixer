import test from 'node:test';
import assert from 'node:assert/strict';
import path from 'node:path';
import { ProcessingVariantStore } from '../src/session/processing-variant-store.js';
import { startHarness } from './helpers/api-harness.js';

const base = '/api/processing-variants';
const list = (h, scope, stage) => h.call('GET', `${base}?scope=${scope}&stage=${stage}`);
const apply = (h, id, target) => h.call('POST', `${base}/${id}/apply`, { target });

test('bibliothèque : modèles protégés, copies nommées persistantes et validation avant écriture', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const { body: native } = await list(h, 'source', 'hp');
  assert.deepEqual(
    native.map(({ model }) => model),
    ['BHiPass', 'RHPF', 'BHiPass4', 'HPF'],
  );
  const original = native[0];
  assert.equal(original.native, true);
  assert.match(original.formula, /BHiPass\.ar/);
  for (const [method, body] of [
    ['PATCH', { note: 'test' }],
    ['DELETE', undefined],
  ]) {
    const response = await h.call(method, `${base}/${original.id}`, body);
    assert.equal(response.status, 409);
    assert.equal(response.body.error.code, 'NATIVE_VARIANT');
  }
  assert.equal((await list(h, 'source', 'mix')).status, 400);
  const [first, second] = await Promise.all([
    h.call('POST', base, { variantId: original.id, note: 'Une note\nlibre' }),
    h.call('POST', base, { variantId: original.id }),
  ]);
  assert.equal(first.status, 201, JSON.stringify(first.body));
  assert.equal(second.status, 201, JSON.stringify(second.body));
  assert.deepEqual([first.body.name, second.body.name].sort(), ['BHiPass · Variante 1', 'BHiPass · Variante 2']);
  assert.notEqual(first.body.id, second.body.id);
  assert.notEqual(first.body.def, second.body.def);
  assert.equal(first.body.native, false);
  assert.deepEqual(first.body.settings, original.settings);
  assert.equal(first.body.formula, original.formula);
  const conflict = await h.call('PATCH', `${base}/${first.body.id}`, { name: second.body.name.toLowerCase() });
  assert.equal(conflict.status, 409);
  assert.equal(conflict.body.error.code, 'VARIANT_NAME_EXISTS');

  const formula = `(${original.formula}) * 0.9`;
  const check = await h.call('POST', `${base}/${first.body.id}/validate`, { formula });
  assert.deepEqual(check, { status: 200, body: { valid: true } });
  assert.equal(h.variants.get(first.body.id).formula, original.formula);
  const changed = await h.call('PATCH', `${base}/${first.body.id}`, { formula, name: 'Essai révisé' });
  assert.equal(changed.status, 200, JSON.stringify(changed.body));
  assert.notEqual(changed.body.def, first.body.def);
  assert.equal(changed.body.id, first.body.id);
  assert.equal(changed.body.note, 'Une note\nlibre');
  const rejected = await h.call('PATCH', `${base}/${first.body.id}`, { formula: 'File.delete("/tmp/file")' });
  assert.equal(rejected.status, 400);
  const reopened = new ProcessingVariantStore(path.dirname(h.variants.file));
  assert.deepEqual(reopened.get(first.body.id), changed.body);

  const { body: output } = await list(h, 'output', 'compressor');
  const copy = await h.call('POST', base, { variantId: output[0].id });
  assert.equal(copy.status, 201, JSON.stringify(copy.body));
  assert.ok(copy.body.def.length <= 64);
});

test('application : instantanés indépendants de la bibliothèque, réglages confirmés et retour au natif', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const { body: source } = await h.call('POST', '/api/sources', { name: 'Source', firstChannel: 1, width: 2 });
  const { body: native } = await list(h, 'source', 'lp');
  const stock = native.find(({ model }) => model === 'MoogFF');
  const processingRoute = `/api/sources/${source.id}/processing/lp`;
  const settings = { ...stock.settings, enabled: true, inserted: true, gain: 3 };
  assert.equal((await h.call('PUT', processingRoute, settings)).status, 200);
  const created = await h.call('POST', base, { scope: 'source', stage: 'lp', target: source.id });
  assert.equal(created.status, 201, JSON.stringify(created.body));
  const variant = created.body;
  assert.deepEqual(variant.settings, settings);
  const applied = await apply(h, variant.id, source.id);
  assert.equal(applied.status, 200, JSON.stringify(applied.body));
  assert.deepEqual(applied.body.sources[0].variants.lp, variant);
  assert.deepEqual(h.store.load().sources[0].variants.lp, variant);
  const { body: preset } = await h.call('POST', '/api/presets', { name: 'Instantané' });

  const revised = await h.call('PATCH', `${base}/${variant.id}`, {
    name: 'Renommée',
    formula: `(${variant.formula}) * 0.9`,
  });
  assert.equal(revised.status, 200, JSON.stringify(revised.body));
  const { body: other } = await h.call('POST', '/api/sources', { name: 'Autre source', firstChannel: 3, width: 2 });
  const both = await apply(h, variant.id, other.id);
  assert.equal(both.status, 200, JSON.stringify(both.body));
  assert.deepEqual(
    both.body.sources.map(({ variants }) => variants.lp),
    [variant, revised.body],
  );
  assert.equal((await h.call('DELETE', `${base}/${variant.id}`)).status, 204);
  assert.deepEqual(h.engine.session().sources[0].variants.lp, variant);
  assert.equal((await apply(h, variant.id, source.id)).status, 404);
  const tweak = await h.call('PUT', processingRoute, { ...settings, gain: 2 });
  assert.equal(tweak.body.processing.lp.gain, 2);
  assert.deepEqual(tweak.body.variants.lp, variant);
  const reset = await apply(h, stock.id, source.id);
  assert.equal(reset.body.sources[0].variants, undefined);
  assert.deepEqual(reset.body.sources[0].processing.lp, stock.settings);
  const restore = await h.call('POST', `/api/presets/${preset.id}/apply`);
  assert.equal(restore.status, 200, JSON.stringify(restore.body));
  assert.deepEqual(restore.body.sources[0].variants.lp, variant);
  assert.equal((await h.call('POST', `${processingRoute}/reset`)).body.variants, undefined);
});

test('application de sortie : l’échec du serveur garde le dernier état confirmé', async (t) => {
  let fail = false;
  const h = await startHarness({
    lang: { reject: (code) => (fail && code.includes('~mxApplyVariant') ? 'Refus simulé' : undefined) },
  });
  t.after(() => h.close());
  const { body: native } = await list(h, 'output', 'limiter');
  const copy = await h.call('POST', base, { variantId: native[0].id, name: 'Limiteur personnel' });
  assert.equal(copy.status, 201, JSON.stringify(copy.body));
  fail = true;
  const rejected = await apply(h, copy.body.id, 'cue');
  assert.equal(rejected.status, 502, JSON.stringify(rejected.body));
  assert.equal(h.engine.session().outputs.cue.variants, undefined);
  assert.equal(h.store.load().outputs.cue.variants, undefined);
  fail = false;
  const applied = await apply(h, copy.body.id, 'cue');
  assert.equal(applied.status, 200, JSON.stringify(applied.body));
  assert.equal(applied.body.outputs.cue.limiter.inserted, true);
  assert.deepEqual(applied.body.outputs.cue.variants.limiter, copy.body);
  assert.equal(applied.body.outputs.master.variants, undefined);
});

test('variables bornées : validation, révision et valeurs indépendantes sur une étape fixe et une copie', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.sourceWithStages({ firstChannel: 1, width: 2 });
  const native = (await list(h, 'source', 'hp')).body[0];
  const control = { name: 'gain_perso', min: 0, max: 2, default: 1 };
  const formula = '(' + native.formula + ') * gain_perso';
  const create = (controls, expression = formula) =>
    h.call('POST', base, { variantId: native.id, formula: expression, controls });
  for (const controls of [
    [],
    [control, control],
    [{ ...control, max: 0 }],
    [{ ...control, default: -1 }],
    [{ ...control, name: 'fx;' }],
    [{ ...control, name: 'dry' }],
  ]) {
    assert.equal((await create(controls)).status, 400);
  }
  assert.equal((await create([control], native.formula)).status, 400);
  const created = await create([control]);
  assert.equal(created.status, 201, JSON.stringify(created.body));
  const { id, def } = created.body;
  const target = 'src-1';
  const edit = (values, revision = def) =>
    h.call('PATCH', base + '/' + id + '/values', { target, values, def: revision });
  assert.equal((await apply(h, id, target)).status, 200);
  assert.equal((await edit({ gain_perso: 1 }, 'ancien')).status, 409);
  for (const values of [{}, { gain_perso: -1 }, { gain_perso: 2.1 }, { bad: 0 }, { gain_perso: '1' }])
    assert.equal((await edit(values)).status, 400);
  const changed = await edit({ gain_perso: 0.25 });
  assert.equal(changed.status, 200, JSON.stringify(changed.body));
  assert.deepEqual(changed.body.sources[0].variants.hp.values, { gain_perso: 0.25 });
  assert.match(h.langs.at(-1).commands().at(-1), /mxVar0: 0.25/);
  const lane = (await h.call('GET', '/api/lanes')).body.find((l) => l.sourceId === target);
  const path = '/api/lanes/' + lane.id + '/steps';
  const placed = await h.call('POST', path, {
    type: 'processing',
    stage: 'hp',
    variantId: id,
    revision: lane.revision,
    after: lane.steps.find((s) => s.stage === 'eq').id,
  });
  assert.equal(placed.status, 200, JSON.stringify(placed.body));
  const copy = placed.body.lane.steps.find((s) => s.custom);
  assert.equal(copy.variant.values, undefined);
  const patch = (values) => h.call('PATCH', path + '/' + copy.id, { revision: placed.body.lane.revision, values });
  assert.equal((await patch({ gain_perso: 4 })).status, 400);
  const updated = await patch({ gain_perso: 2 });
  assert.equal(updated.status, 200, JSON.stringify(updated.body));
  assert.match(h.langs.at(-1).commands().at(-1), /~mxLaneSet.*mxVar0: 2/);
  const loaded = h.store.load();
  assert.equal(loaded.sources[0].variants.hp.values.gain_perso, 0.25);
  assert.equal(
    loaded.lanes.find((l) => l.id === lane.id).steps.find((s) => s.id === copy.id).variant.values.gain_perso,
    2,
  );
  assert.equal(h.variants.get(id).values, undefined);
  const revised = await h.call('PATCH', base + '/' + id, { controls: [{ ...control, max: 4 }] });
  assert.equal(revised.status, 200);
  assert.notEqual(revised.body.def, def);
  assert.equal((await edit({ gain_perso: 4 })).status, 400);
  assert.equal((await h.call('DELETE', base + '/' + id)).status, 204);
  assert.equal((await edit({ gain_perso: 0 })).status, 200);
});

test('variable de sortie : réglage Master persistant, Cue indépendant', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const native = (await list(h, 'output', 'limiter')).body[0];
  const draft = {
    controls: [{ name: 'niveau', min: 0, max: 1, default: 0.75 }],
    formula: '(' + native.formula + ') * niveau',
  };
  assert.equal((await h.call('POST', base + '/' + native.id + '/validate', draft)).status, 200);
  const { body: copy } = await h.call('POST', base, { variantId: native.id, ...draft });
  for (const output of ['master', 'cue']) assert.equal((await apply(h, copy.id, output)).status, 200);
  const changed = await h.call('PATCH', base + '/' + copy.id + '/values', {
    target: 'master',
    values: { niveau: 0.5 },
  });
  assert.equal(changed.status, 200, JSON.stringify(changed.body));
  assert.equal(changed.body.outputs.master.variants.limiter.values.niveau, 0.5);
  assert.match(h.langs.at(-1).commands().at(-1), /mxVar0: 0.5/);
  const restored = h.store.load().outputs;
  assert.equal(restored.master.variants.limiter.values.niveau, 0.5);
  assert.equal(restored.cue.variants.limiter.values, undefined);
});
