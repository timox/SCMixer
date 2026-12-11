import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { startHarness } from './helpers/api-harness.js';
import { defaultSourceProcessing } from '../src/contract/schemas.js';

const EQ = (low) => ({ ...defaultSourceProcessing().eq, low });

async function sessionWithAB(h) {
  const a = (await h.call('POST', '/api/sources', { name: 'A', firstChannel: 1, width: 1 })).body;
  const b = (await h.call('POST', '/api/sources', { name: 'B', firstChannel: 3, width: 2 })).body;
  await h.call('PUT', `/api/sources/${b.id}/processing/eq`, EQ(0.7));
  await h.call('PUT', '/api/outputs/cue/limiter', { enabled: true, ceilingDb: -3, durMs: 10, controlLag: 0 });
  return { a, b };
}

const snapshot = (state) => ({ sources: state.sources, outputs: state.outputs });

test('formes EQ : validation du PUT et du PATCH fusionné, compatibilité des sessions et presets antérieurs', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const { a } = await sessionWithAB(h);
  for (const [url, eq] of [
    [`/api/sources/${a.id}/processing/eq`, a.processing.eq],
    ['/api/outputs/master/eq', (await h.call('GET', '/api/state')).body.outputs.master.eq],
  ]) {
    const both = { band1Notch: true, band1BandPass: true };
    assert.equal((await h.call('PUT', url, { ...eq, ...both })).status, 400);
    assert.equal((await h.call('PATCH', url, { band1BandPass: true })).status, 200);
    assert.equal((await h.call('PATCH', url, { band1Notch: true })).status, 400);
    assert.equal(
      (await h.call('PATCH', url, { band1Notch: true, band1BandPass: false, band1Enabled: true })).status,
      200,
    );
  }
  const saved = snapshot((await h.call('GET', '/api/state')).body);
  const savedSession = h.store.load();
  const { body: preset } = await h.call('POST', '/api/presets', { name: 'Ancien EQ' });
  for (const file of [h.store.file, h.presets.fileOf(preset.id)]) {
    const data = JSON.parse(fs.readFileSync(file, 'utf8'));
    const session = data.content ?? data;
    const eqs = session.lanes.flatMap((l) => l.steps.filter((st) => st.stage === 'eq' && !st.custom));
    assert.equal(eqs.length, 4);
    for (const { settings: eq } of eqs) {
      for (const band of ['band1', 'band2', 'band3']) delete eq[band + 'BandPass'];
    }
    fs.writeFileSync(file, JSON.stringify(data));
  }
  assert.deepEqual(h.store.load(), savedSession);
  const applied = await h.call('POST', `/api/presets/${preset.id}/apply`);
  assert.equal(applied.status, 200);
  assert.deepEqual(snapshot(applied.body), saved);
});

test("presets : création, liste, application qui restaure exactement l'instantané", async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const { a, b } = await sessionWithAB(h);
  await h.call('PATCH', `/api/sources/${b.id}/processing/mix`, { useSplay: true });
  const named = await h.call('PATCH', `/api/sources/${b.id}/processing/eq`, { band1Name: 'Résonance caisse' });
  assert.equal(named.body.processing.eq.band1Name, 'Résonance caisse');
  assert.doesNotMatch(h.langs[0].commands().at(-1), /band1Name|Résonance caisse/);
  const saved = snapshot((await h.call('GET', '/api/state')).body);

  const created = await h.call('POST', '/api/presets', { name: 'Deux sources' });
  assert.equal(created.status, 201);
  assert.equal(created.body.id, 'preset-1');
  assert.equal(created.body.name, 'Deux sources');
  assert.deepEqual(
    (await h.call('GET', '/api/presets')).body.map((p) => p.id),
    ['preset-1'],
  );

  // Divergence : suppression de A, ajout de C, changement de l'EQ de B et du limiteur de Cue.
  assert.equal((await h.call('DELETE', `/api/sources/${a.id}`)).status, 204);
  const c = (await h.call('POST', '/api/sources', { name: 'C', firstChannel: 10, width: 5 })).body;
  await h.call('PUT', `/api/sources/${b.id}/processing/eq`, EQ(0.2));
  await h.call('PUT', '/api/outputs/cue/limiter', { enabled: false, ceilingDb: -1, durMs: 10, controlLag: 0 });

  await h.call('PATCH', `/api/sources/${b.id}/processing/mix`, { useSplay: false });
  const before = h.langs[0].commands().length;
  const applied = await h.call('POST', '/api/presets/preset-1/apply');
  assert.equal(applied.status, 200);
  assert.deepEqual(snapshot(applied.body), saved);
  assert.deepEqual(snapshot((await h.call('GET', '/api/state')).body), saved);

  // Un seul passage par sclang : C sort en fondu, B est remplacé en fondu enchaîné, A revient.
  const commands = h.langs[0].commands().slice(before);
  assert.equal(commands.length, 1);
  const code = commands[0];
  assert.match(code, new RegExp(`~mxRemoveSource\\.\\("${c.id}"\\)`));
  assert.match(code, new RegExp(`~mxReplaceSource\\.\\("${b.id}"`));
  assert.match(code, new RegExp(`~mxAddSource\\.\\("${a.id}"`));
  assert.ok(code.indexOf('~mxRemoveSource') < code.indexOf('~mxAddSource'), 'retrait avant ajout');
  assert.match(code, /~mxOutputApply\.\(\\cue, \[\(op: \\ensure, key: \\infraHpf, /);

  // Les identifiants ne sont jamais réutilisés : la source suivante ne reprend pas celui de C.
  const d = (await h.call('POST', '/api/sources', { name: 'D', firstChannel: 20, width: 1 })).body;
  assert.ok(Number(d.id.slice(4)) > Number(c.id.slice(4)));
});

test('preset contenant un modèle indisponible : 409, session et fichier inchangés', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await sessionWithAB(h);
  await h.call('POST', '/api/presets', { name: 'P' });
  const file = h.presets.fileOf('preset-1');
  const preset = JSON.parse(fs.readFileSync(file, 'utf8'));
  const compressor = preset.content.lanes
    .find((l) => l.outputId === 'master')
    .steps.find((st) => st.stage === 'compressor').settings;
  compressor.model = 'FaustRMS';
  compressor.inserted = true;
  fs.writeFileSync(file, JSON.stringify(preset));
  const fileBefore = fs.readFileSync(file, 'utf8');
  const stateBefore = (await h.call('GET', '/api/state')).body;
  const commandsBefore = h.langs[0].commands().length;

  const r = await h.call('POST', '/api/presets/preset-1/apply');
  assert.equal(r.status, 409);
  assert.equal(r.body.error.code, 'MODEL_UNAVAILABLE');
  assert.deepEqual((await h.call('GET', '/api/state')).body, stateBefore);
  assert.equal(fs.readFileSync(file, 'utf8'), fileBefore);
  assert.equal(h.langs[0].commands().length, commandsBefore, 'aucun code sclang');
});

test('presets : suppression, inconnu, nom invalide, moteur arrêté', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  assert.equal((await h.call('DELETE', '/api/presets/preset-9')).status, 404);
  assert.equal((await h.call('POST', '/api/presets/preset-9/apply')).status, 404);
  assert.equal((await h.call('POST', '/api/presets', { name: '' })).status, 400);
  assert.equal((await h.call('POST', '/api/presets', { name: 'X', extra: 1 })).status, 400);
  await h.call('POST', '/api/presets', { name: 'X' });
  assert.equal((await h.call('DELETE', '/api/presets/preset-1')).status, 204);
  assert.deepEqual((await h.call('GET', '/api/presets')).body, []);

  await h.call('POST', '/api/presets', { name: 'Y' });
  await h.engine.stop();
  const r = await h.call('POST', '/api/presets/preset-2/apply');
  assert.equal(r.status, 409);
  assert.equal(r.body.error.code, 'ENGINE_NOT_RUNNING');
});
