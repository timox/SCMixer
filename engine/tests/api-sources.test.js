import test from 'node:test';
import assert from 'node:assert/strict';
import { startHarness, fakeTimoxVasio } from './helpers/api-harness.js';
import { defaultSourceProcessing } from '../src/contract/schemas.js';

const D = defaultSourceProcessing();

const NEW = { name: 'A', firstChannel: 1, width: 2 };
// Réglages d'une source dont les étages fixes sont présents (h.sourceWithStages), filtres exceptés.
const DS = Object.fromEntries(
  Object.entries(D).map(([stage, v]) => [
    stage,
    'inserted' in v && !['hp', 'lp'].includes(stage) ? { ...v, inserted: true } : v,
  ]),
);

test('POST /api/sources : 201, src-1 et traitement par défaut', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const r = await h.call('POST', '/api/sources', NEW);
  assert.equal(r.status, 201);
  assert.equal(r.body.id, 'src-1');
  assert.equal(r.body.processing.mix.volume, 1);
  assert.equal(r.body.processing.hp.model, 'BHiPass');
  const list = await h.call('GET', '/api/sources');
  assert.deepEqual(
    list.body.map((s) => s.id),
    ['src-1'],
  );
  assert.equal((await h.call('GET', '/api/sources/src-1')).body.name, 'A');
});

test('création : champ inconnu 400, partage signalé, création possible moteur arrêté', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const bad = await h.call('POST', '/api/sources', { ...NEW, extra: 1 });
  assert.equal(bad.status, 400);
  assert.equal(bad.body.error.code, 'VALIDATION');
  await h.call('POST', '/api/sources', NEW);
  const overlap = await h.call('POST', '/api/sources', { name: 'B', firstChannel: 2, width: 1 });
  assert.equal(overlap.status, 201);
  assert.equal(overlap.body.warnings[0].code, 'INPUT_SHARED');
  const g = await startHarness({ running: false });
  t.after(() => g.close());
  const stopped = await g.call('POST', '/api/sources', NEW);
  assert.equal(stopped.status, 201);
  assert.equal(g.store.load().sources[0].id, stopped.body.id);
});

test('JSON malformé : 400 VALIDATION', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const r = await h.call('POST', '/api/sources', '{"name":');
  assert.equal(r.status, 400);
  assert.equal(r.body.error.code, 'VALIDATION');
});

test('PUT processing/eq avec champ en trop : 400 VALIDATION', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.call('POST', '/api/sources', NEW);
  const r = await h.call('PUT', '/api/sources/src-1/processing/eq', { low: 0.5, mid: 0.5, high: 0.5, extra: 1 });
  assert.equal(r.status, 400);
  assert.equal(r.body.error.code, 'VALIDATION');
});

test('PUT processing/hp RHPF : 200 et nœud créé par le plan de couloir', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.sourceWithStages(NEW);
  const r = await h.call('PUT', '/api/sources/src-1/processing/hp', {
    ...DS.hp,
    inserted: true,
    enabled: true,
    model: 'RHPF',
    freq: 0.3,
    q: 2,
  });
  assert.equal(r.status, 200);
  assert.equal(r.body.processing.hp.model, 'RHPF');
  const last = h.langs[0].commands().at(-1);
  assert.match(
    last,
    /~mxSourceApply\.\("src-1", \[\(op: \\create, key: \\hp, def: \\hpRHPF, controls: \(.*model: \\RHPF.*after: \\eq\)\]/,
  );
});

test('HPF et LPF : changer de modèle conserve la résonance du modèle précédent', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.call('POST', '/api/sources', NEW);
  for (const [stage, model] of [
    ['hp', 'HPF'],
    ['lp', 'LPF'],
  ]) {
    const url = '/api/sources/src-1/processing/' + stage;
    await h.call('PATCH', url, { q: 4 });
    const simple = await h.call('PATCH', url, { model });
    assert.equal(simple.status, 200);
    assert.equal(simple.body.processing[stage].model, model);
    const restored = await h.call('PATCH', url, { model: D[stage].model });
    assert.equal(restored.body.processing[stage].q, 4);
  }
});

test('PUT bandCompressor/{band} et étage inconnu', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.sourceWithStages(NEW);
  const band = {
    ...DS.bandCompressor.mid,
    thresholdDb: -30,
    slopeAbove: 0.5,
    attackMs: 5,
    releaseMs: 50,
    mul: 1.2,
    bypass: false,
  };
  const r = await h.call('PUT', '/api/sources/src-1/processing/bandCompressor/mid', band);
  assert.equal(r.status, 200);
  assert.deepEqual(r.body.processing.bandCompressor.mid, band);
  assert.match(h.langs[0].commands().at(-1), /\(op: \\set, key: \\dyn, controls: \([^)]*midThresholdDb: -30/);
  assert.equal((await h.call('PUT', '/api/sources/src-1/processing/bandCompressor/top', band)).status, 404);
  assert.equal((await h.call('PUT', '/api/sources/src-1/processing/nope', {})).status, 404);
});

test('RAZ par étage : tout étage de source rétablit son défaut, étage inconnu 404', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.sourceWithStages(NEW);
  await h.call('PUT', '/api/sources/src-1/processing/lp', {
    ...DS.lp,
    inserted: true,
    enabled: true,
    model: 'RLPF',
    freq: 0.2,
    q: 3,
  });
  await h.call('PUT', '/api/sources/src-1/processing/eq', { ...DS.eq, low: 0.2 });
  const r = await h.call('POST', '/api/sources/src-1/processing/lp/reset');
  assert.equal(r.status, 200);
  // La remise à zéro garde la présence de l'étage : le filtre reste inséré, son modèle redevient BLowPass.
  assert.deepEqual(r.body.processing.lp, { ...DS.lp, inserted: true });
  assert.equal(r.body.processing.eq.low, 0.2);
  assert.match(
    h.langs[0].commands().at(-1),
    /~mxSourceApply\.\("src-1", \[\(op: \\replace, key: \\lp, def: \\lpBLowPass/,
  );
  for (const stage of ['mix', 'input', 'inputCompressor', 'eq', 'hp', 'pitch']) {
    const s = await h.call('POST', `/api/sources/src-1/processing/${stage}/reset`);
    assert.equal(s.status, 200, stage);
    assert.deepEqual(s.body.processing[stage], DS[stage]);
  }
  assert.equal((await h.call('POST', '/api/sources/src-1/processing/nope/reset')).status, 404);
  assert.equal((await h.call('POST', '/api/sources/src-9/processing/eq/reset')).status, 404);
});

test("RAZ d'une bande du multibande et de la répartition", async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.sourceWithStages(NEW);
  await h.call('PUT', '/api/sources/src-1/processing/bandCompressor/mid', {
    ...DS.bandCompressor.mid,
    thresholdDb: -30,
    bypass: false,
  });
  await h.call('PUT', '/api/sources/src-1/processing/bandCompressor/crossover', {
    ...DS.bandCompressor.crossover,
    lowMidFreq: 300,
  });
  const r = await h.call('POST', '/api/sources/src-1/processing/bandCompressor/mid/reset');
  assert.equal(r.status, 200);
  assert.deepEqual(r.body.processing.bandCompressor.mid, DS.bandCompressor.mid);
  assert.equal(r.body.processing.bandCompressor.crossover.lowMidFreq, 300);
  assert.match(h.langs[0].commands().at(-1), /key: \\dyn, controls: \([^)]*midThresholdDb: -20/);
  const c = await h.call('POST', '/api/sources/src-1/processing/bandCompressor/crossover/reset');
  assert.deepEqual(c.body.processing.bandCompressor.crossover, DS.bandCompressor.crossover);
  assert.equal((await h.call('POST', '/api/sources/src-1/processing/bandCompressor/top/reset')).status, 404);
});

test('RAZ de toute la source : chaîne complète, mix compris, nom et canaux gardés', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.sourceWithStages(NEW);
  await h.call('PUT', '/api/sources/src-1/processing/mix', { ...DS.mix, volume: 0.3, mute: true });
  await h.call('PUT', '/api/sources/src-1/processing/bandCompressor/high', {
    ...DS.bandCompressor.high,
    bypass: false,
  });
  const r = await h.call('POST', '/api/sources/src-1/processing/reset');
  assert.equal(r.status, 200);
  // Toute la source revient à une source neuve : couloir vide, étages facultatifs retirés de scsynth.
  assert.deepEqual(r.body.processing, D);
  assert.deepEqual([r.body.name, r.body.firstChannel, r.body.width], ['A', 1, 2]);
  // Seuls les nœuds touchés reçoivent une opération : réglage du mix, retrait des étages facultatifs.
  const code = h.langs[0].commands().at(-1);
  assert.match(code, /\(op: \\set, key: \\mix, controls: \(volume: 1, mute: 0\)\)/);
  assert.match(code, /\(op: \\free, key: \\dyn\)/);
  assert.equal((await h.call('POST', '/api/sources/src-9/processing/reset')).status, 404);
});

test('lp/reset-state : 400 sur BLowPass, ok sur MoogFF', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.call('POST', '/api/sources', NEW);
  const bad = await h.call('POST', '/api/sources/src-1/processing/lp/reset-state');
  assert.equal(bad.status, 400);
  assert.equal(bad.body.error.code, 'VALIDATION');
  await h.call('PUT', '/api/sources/src-1/processing/lp', { ...D.lp, enabled: true, model: 'MoogFF', freq: 0.5 });
  const ok = await h.call('POST', '/api/sources/src-1/processing/lp/reset-state');
  assert.equal(ok.status, 200);
  assert.match(h.langs[0].commands().at(-1), /~mxResetMoog\.\("src-1"\)/);
});

test('PATCH : nom seul sans recréation, largeur recrée la source ; DELETE 204', async (t) => {
  // Source de largeur 4 enregistrée avant le démarrage : scsynth ouvre ses 4 entrées.
  const h = await startHarness({ running: false });
  t.after(() => h.close());
  await h.call('POST', '/api/sources', { ...NEW, width: 4 });
  await h.engine.start();
  await h.call('PATCH', '/api/sources/src-1', { width: 2 });
  const n = h.langs[0].commands().length;
  const renamed = await h.call('PATCH', '/api/sources/src-1', { name: 'Z' });
  assert.equal(renamed.status, 200);
  assert.equal(renamed.body.name, 'Z');
  assert.doesNotMatch(h.langs[0].commands().slice(n).join('\n'), /mxAddSource|mxRemoveSource/);
  const wide = await h.call('PATCH', '/api/sources/src-1', { width: 4 });
  assert.equal(wide.body.width, 4);
  const code = h.langs[0].commands().at(-1);
  // Un seul appel : construction de la largeur, puis fondu enchaîné ancienne/nouvelle chaîne dans un seul bundle.
  assert.match(code, /~mxReplaceSource\.\("src-1", 0, \[1, 2, 3, 4\], 4,/);
  assert.doesNotMatch(code, /mxRemoveSource|mxAddSource/);
  const regrouped = await h.call('PATCH', '/api/sources/src-1', {
    inputs: [
      { first: 1, width: 1 },
      { first: 2, width: 2 },
      { first: 4, width: 1 },
    ],
  });
  assert.equal(regrouped.status, 200);
  assert.match(h.langs[0].commands().at(-1), /~mxReplaceSource.*\[0, -1, 1, 0\]\)/);
  assert.equal((await h.call('PATCH', '/api/sources/src-1', {})).status, 400);
  const del = await h.call('DELETE', '/api/sources/src-1');
  assert.equal(del.status, 204);
  assert.equal((await h.call('GET', '/api/sources/src-1')).status, 404);
});

test('identifiant numérique ou inconnu : 404', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const eq = { low: 0.5, mid: 0.5, high: 0.5 };
  assert.equal((await h.call('PUT', '/api/sources/0/processing/eq', eq)).status, 404);
  assert.equal((await h.call('GET', '/api/sources/0')).status, 404);
  assert.equal((await h.call('DELETE', '/api/sources/src-9')).body.error.code, 'NOT_FOUND');
});

test('dimensionnement dépassé : 409 ENGINE_RESTART_REQUIRED, source non créée', async (t) => {
  const h = await startHarness({ engineOptions: { sizing: { maxSourceWidth: 2, maxSources: 1 } } });
  t.after(() => h.close());
  const wide = await h.call('POST', '/api/sources', { name: 'A', firstChannel: 1, width: 3 });
  assert.equal(wide.status, 409);
  assert.equal(wide.body.error.code, 'ENGINE_RESTART_REQUIRED');
  assert.equal((await h.call('POST', '/api/sources', { name: 'A', firstChannel: 1, width: 2 })).status, 201);
  const many = await h.call('POST', '/api/sources', { name: 'B', firstChannel: 3, width: 1 });
  assert.equal(many.status, 409);
  assert.equal(many.body.error.code, 'ENGINE_RESTART_REQUIRED');
  const grow = await h.call('PATCH', '/api/sources/src-1', { width: 3 });
  assert.equal(grow.status, 409);
  assert.equal(grow.body.error.code, 'ENGINE_RESTART_REQUIRED');
  assert.deepEqual(
    (await h.call('GET', '/api/sources')).body.map((s) => [s.id, s.width]),
    [['src-1', 2]],
  );
});

test('anciens champs refusés (400 VALIDATION) : ratio, makeupDb, étages incomplets, contrôles hors plage', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.call('POST', '/api/sources', NEW);
  const rejected = async (path, body) => {
    const r = await h.call('PUT', `/api/sources/src-1/processing/${path}`, body);
    assert.equal(r.status, 400, `${path} ${JSON.stringify(body)}`);
    assert.equal(r.body.error.code, 'VALIDATION');
  };
  const oldBand = { thresholdDb: -20, ratio: 4, attackMs: 10, releaseMs: 100, makeupDb: 0, bypass: true };
  await rejected('inputCompressor', oldBand);
  await rejected('bandCompressor/low', oldBand);
  await rejected('inputCompressor', { ...D.inputCompressor, ratio: 4 });
  await rejected('inputCompressor', { ...D.inputCompressor, makeupDb: 0 });
  await rejected('bandCompressor/mid', { ...D.bandCompressor.mid, ratio: 4 });
  await rejected('eq', { low: 0.5, mid: 0.5, high: 0.5 });
  await rejected('hp', { enabled: true, model: 'BHiPass', freq: 0, q: 1, mul: 1, add: 0 });
  await rejected('pitch', { semitones: 3 });
  await rejected('mix', { volume: 1, cue: 0, mute: false, balance: 0.5 });
  await rejected('inputCompressor', { ...D.inputCompressor, slopeAbove: 11 });
  await rejected('hp', { ...D.hp, minHz: 5000, maxHz: 100 });
  await rejected('pitch', { ...D.pitch, windowSize: 0.3 });
  await rejected('pitch', { ...D.pitch, windowSize: 0.05, timeDispersion: 0.1 });
  await rejected('eq', { ...D.eq, controlLag: -1 });
  await rejected('bandCompressor/crossover', { ...D.bandCompressor.crossover, lowMidFreq: 5000, midHighFreq: 4000 });
  assert.deepEqual((await h.call('GET', '/api/sources/src-1')).body.processing, D);
});

test('PUT bandCompressor/crossover : filtres de répartition, noms de contrôles préfixés', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.sourceWithStages(NEW);
  const crossover = { ...DS.bandCompressor.crossover, lowMidFreq: 300, lowLp2Mul: 0.9, midHp1Add: 0.01 };
  const r = await h.call('PUT', '/api/sources/src-1/processing/bandCompressor/crossover', crossover);
  assert.equal(r.status, 200);
  assert.deepEqual(r.body.processing.bandCompressor.crossover, crossover);
  const code = h.langs[0].commands().at(-1);
  assert.match(code, /\(op: \\set, key: \\dyn, controls: \(crossoverLowMidFreq: 300, /);
  assert.match(code, /crossoverLowLp2Mul: 0\.9/);
  assert.match(code, /crossoverMidHp1Add: 0\.01/);
});

test('étage mis à jour : le code sclang porte les noms de contrôles du contrat (préfixe de groupe si la SynthDef en porte plusieurs)', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.sourceWithStages(NEW);
  await h.call('PUT', '/api/sources/src-1/processing/inputCompressor', {
    ...DS.inputCompressor,
    slopeBelow: 1.5,
    mul: 2,
    bypass: false,
  });
  assert.match(
    h.langs[0].commands().at(-1),
    /\(op: \\set, key: \\inputCompressor, controls: \(slopeBelow: 1\.5, mul: 2, bypass: 0\)\)/,
  );
  await h.call('PUT', '/api/sources/src-1/processing/eq', { ...DS.eq, lowFreq: 120, midRq: 0.9 });
  assert.match(h.langs[0].commands().at(-1), /\(op: \\set, key: \\eq, controls: \(lowFreq: 120, midRq: 0\.9\)\)/);
  await h.call('PUT', '/api/sources/src-1/processing/pitch', { ...DS.pitch, semitones: 5, blend: 1, windowSize: 0.1 });
  assert.match(
    h.langs[0].commands().at(-1),
    /\(op: \\replace, key: \\pitch, def: \\pitch, controls: \(semitones: 5, blend: 1, level: 1, windowSize: 0\.1, /,
  );
});
test('prévisualiser publie les mêmes noms et avertissements que le stockage, sans créer de source', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.call('POST', '/api/sources', { name: 'Console', inputs: [{ first: 8, width: 2, name: 'Retour' }] });
  const body = {
    inputs: [
      { first: 9, width: 2, name: 'Retour' },
      { first: 3, width: 1 },
    ],
  };
  const preview = await h.call('POST', '/api/sources/preview', body);
  assert.equal(preview.status, 200);
  assert.equal(preview.body.source.defaultName, 'Source 1');
  assert.equal(preview.body.source.inputs[1].displayName, 'Entrée 3');
  assert.deepEqual(preview.body.source.inputs[0].sameNameAs, ['src-1.in1']);
  assert.deepEqual(preview.body.source.inputs[0].sharedWith, ['src-1.in1']);
  assert.equal((await h.call('GET', '/api/sources')).body.length, 1);
  const created = await h.call('POST', '/api/sources', body);
  assert.equal(created.status, 201);
  assert.deepEqual(created.body, preview.body.source);
  const source = created.body;
  const [a, b] = source.inputs.map(({ id, width, first, name }) => ({ id, width, first, name }));
  const reversed = await h.call('PATCH', '/api/sources/' + source.id, { inputs: [b, a] });
  assert.equal(reversed.status, 200);
  assert.deepEqual(
    reversed.body.inputs.map((i) => i.id),
    [b.id, a.id],
  );
  assert.equal(reversed.body.firstChannel, 3);
  assert.equal((await h.call('GET', '/api/state')).body.inputDevice.pairAlignment, 'any');
});

test(
  'callbacks absents : créer, renommer et retirer, puis restaurer la dernière version',
  { timeout: 5000 },
  async (t) => {
    const reports = [];
    let activations = 0;
    let activate;
    const timoxVasio = {
      ...fakeTimoxVasio(),
      updateRouting: (session) => reports.push(session),
      publishInputs: (session) => {
        activations++;
        reports.push(session);
        return new Promise((resolve) => {
          activate = resolve;
        });
      },
    };
    const h = await startHarness({ running: false, engineOptions: { timoxVasio } });
    t.after(() => h.close());
    const create = () => h.call('POST', '/api/sources', { inputs: [{ first: 5, width: 2 }] });
    const first = await create();
    assert.equal(first.status, 201);
    const started = await h.call('POST', '/api/engine/start');
    assert.equal(started.status, 202);
    assert.equal(started.body.status, 'waitingTimox');
    const second = await create();
    assert.equal(second.status, 201);
    const input = second.body.inputs[0];
    const renamed = await h.call('PATCH', '/api/sources/' + second.body.id, {
      inputs: [{ id: input.id, first: input.first, width: input.width, name: 'Batterie' }],
    });
    assert.equal(renamed.body.inputs[0].displayName, 'Batterie');
    assert.equal((await h.call('DELETE', '/api/sources/' + first.body.id)).status, 204);
    assert.deepEqual(reports.at(-1), h.store.load());
    activate();
    while (h.engine.state().status !== 'running') await new Promise((resolve) => setImmediate(resolve));
    const beforeLive = activations;
    // La nouvelle source partage les canaux déjà actifs : seule la déclaration change.
    const live = await create();
    assert.equal(live.status, 201);
    assert.equal(activations, beforeLive);
    assert.equal(h.engine.state().status, 'running');
    assert.deepEqual(reports.at(-1), h.store.load());
  },
);

test('source alimentée par une application : liste des applications, routes à la création et au retrait', async (t) => {
  const applied = [];
  const timoxVasio = {
    ...fakeTimoxVasio(),
    applications: async () => [{ application: 'reaper.exe', pid: 515, outputChannels: [1, 2] }],
    applyRoutes: async (session) => {
      const feeds = session.sources.flatMap((s) => s.inputs.filter((i) => i.feed).map((i) => [i.id, i.feed]));
      applied.push(feeds);
      return {
        master: 'unassigned',
        cue: 'unassigned',
        feeds: Object.fromEntries(feeds.map(([id]) => [id, 'routed'])),
      };
    },
  };
  const h = await startHarness({ engineOptions: { timoxVasio } });
  t.after(() => h.close());
  assert.deepEqual((await h.call('GET', '/api/sources/applications')).body, [
    { application: 'reaper.exe', pid: 515, outputChannels: [1, 2] },
  ]);
  const feed = { application: 'reaper.exe', channel: 1 };
  assert.equal(
    (
      await h.call('POST', '/api/sources', {
        inputs: [{ first: 1, width: 2, feed: { application: 'a/b', channel: 1 } }],
      })
    ).status,
    400,
  );
  const created = await h.call('POST', '/api/sources', { inputs: [{ first: 1, width: 2, feed }] });
  assert.equal(created.status, 201);
  assert.deepEqual(created.body.inputs[0].feed, feed);
  assert.equal(created.body.displayName, 'reaper');
  const wait = async (n) => {
    const until = Date.now() + 1000;
    while (applied.length < n && Date.now() < until) await new Promise((resolve) => setTimeout(resolve, 10));
  };
  await wait(2);
  assert.deepEqual(applied.at(-1), [[created.body.inputs[0].id, feed]]);
  assert.equal((await h.call('DELETE', `/api/sources/${created.body.id}`)).status, 204);
  await wait(3);
  assert.deepEqual(applied.at(-1), []);
});

test('source au-delà des entrées ouvertes : redémarrage avec les entrées nécessaires, sans ancien profil API 1.1', async (t) => {
  const declared = [];
  const timoxVasio = {
    ...fakeTimoxVasio(),
    declareScsynthChannels: async (inputs, outputs) => declared.push([inputs, outputs]),
  };
  const h = await startHarness({ engineOptions: { timoxVasio, fixedInputChannels: null } });
  t.after(() => h.close());
  assert.deepEqual(declared, []);
  assert.equal(h.engine.state().openInputChannels, 2);
  const created = await h.call('POST', '/api/sources', { inputs: [{ first: 5, width: 2 }] });
  assert.equal(created.status, 201);
  const until = Date.now() + 2000;
  while ((h.engine.state().status !== 'running' || h.langs.length < 2) && Date.now() < until)
    await new Promise((resolve) => setTimeout(resolve, 10));
  assert.equal(h.langs.length, 2);
  assert.equal(h.engine.state().status, 'running');
  assert.equal(h.engine.state().openInputChannels, 6);
  assert.deepEqual(declared, []);
  assert.deepEqual(
    h.engine.session().sources.map((s) => s.inputs.map((i) => i.first)),
    [[5]],
  );
  // Une source dans les entrées déjà ouvertes ne redémarre pas le moteur.
  assert.equal((await h.call('POST', '/api/sources', { inputs: [{ first: 1, width: 2 }] })).status, 201);
  await new Promise((resolve) => setTimeout(resolve, 50));
  assert.equal(h.langs.length, 2);
});

test('suppression : retire la source et ses bandes de la session persistée', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const created = await h.sourceWithStages(NEW);
  const sourceId = created.body.id;
  const lane = (await h.call('GET', '/api/lanes')).body.find((l) => l.sourceId === sourceId);
  const split = await h.call('POST', '/api/lanes/' + lane.id + '/steps', {
    type: 'splitter',
    bands: 2,
    cuts: [1000],
    after: lane.steps.find((s) => s.stage === 'eq').id,
    revision: lane.revision,
  });
  assert.equal(split.status, 200, JSON.stringify(split.body));
  const deleted = await h.call('DELETE', '/api/sources/' + sourceId);
  assert.equal(deleted.status, 204, JSON.stringify(deleted.body));
  assert.deepEqual((await h.call('GET', '/api/state')).body.sources, []);
  assert.ok(!(await h.call('GET', '/api/lanes')).body.some((l) => l.kind === 'source' || l.kind === 'band'));
  assert.deepEqual(h.store.load().sources, []);
  await h.engine.restart();
  assert.deepEqual((await h.call('GET', '/api/state')).body.sources, []);
});

test('source fichier : sans entrée TimoxVasio, lecture en place, retour au début, pause au redémarrage', async (t) => {
  const { mkdtemp, rm, writeFile } = await import('node:fs/promises');
  const { tmpdir } = await import('node:os');
  const { join } = await import('node:path');
  const h = await startHarness();
  t.after(() => h.close());
  const dir = await mkdtemp(join(tmpdir(), 'scmixer-source-file-'));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const wav = join(dir, 'Mon morceau.wav');
  await writeFile(wav, Buffer.alloc(44));
  await writeFile(join(dir, 'morceau.mp3'), Buffer.alloc(16));
  for (const [body, pattern] of [
    [{ file: { path: join(dir, 'absent.wav') } }, /introuvable/],
    [{ file: { path: join(dir, 'morceau.mp3') } }, /WAV, AIFF ou FLAC/],
    [{ file: { path: wav }, firstChannel: 1, width: 2 }, /soit un fichier/],
    [{ file: { path: wav }, width: 4 }, /mono ou stéréo/],
  ]) {
    const refused = await h.call('POST', '/api/sources', body);
    assert.equal(refused.status, 400, JSON.stringify(body));
    assert.match(JSON.stringify(refused.body), pattern);
  }
  const created = await h.call('POST', '/api/sources', { file: { path: wav } });
  assert.equal(created.status, 201, JSON.stringify(created.body));
  const source = created.body;
  // Le lecteur de fichier ne lit pas mul ni add : refusés plutôt que confirmés sans effet ; le gain reste réglable.
  const mul = await h.call('PATCH', `/api/sources/${source.id}/processing/input`, { mul: 0 });
  assert.equal(mul.status, 400, JSON.stringify(mul.body));
  const gain = await h.call('PATCH', `/api/sources/${source.id}/processing/input`, { gain: 0.25 });
  assert.equal(gain.status, 200, JSON.stringify(gain.body));
  assert.deepEqual(source.inputs, []);
  assert.equal(source.width, 2);
  assert.equal(source.displayName, 'Mon morceau');
  assert.deepEqual(source.file, { path: wav, playing: false, loop: true });
  const add = h.langs
    .at(-1)
    .commands()
    .find((c) => c.includes('~mxAddSource'));
  assert.match(
    add,
    /~mxAddSource\.\("src-1", \d+, \[\], 2, .*\[-1, 1\], \(path: ".*Mon morceau\.wav", playing: false, loop: true\)\)/,
  );
  // Lecture et boucle réglées en place, sans reconstruire la source.
  const played = await h.call('PATCH', '/api/sources/src-1', { file: { playing: true } });
  assert.equal(played.status, 200, JSON.stringify(played.body));
  assert.equal(played.body.file.playing, true);
  assert.match(h.langs.at(-1).commands().at(-1), /~mxSourceFileSet\.\("src-1", \(playing: 1, loop: 1\)\)/);
  const restart = await h.call('POST', '/api/sources/src-1/file/restart');
  assert.equal(restart.status, 204, JSON.stringify(restart.body));
  assert.match(h.langs.at(-1).commands().at(-1), /~mxSourceFileRestart\.\("src-1", \(playing: 1/);
  // Une source TimoxVasio n'a pas de fichier à relire ni à choisir.
  const other = await h.call('POST', '/api/sources', NEW);
  assert.equal((await h.call('POST', `/api/sources/${other.body.id}/file/restart`)).status, 400);
  assert.equal((await h.call('PATCH', `/api/sources/${other.body.id}`, { file: { playing: true } })).status, 400);
  // Un fichier choisi depuis une page web est refusé.
  const foreign = await fetch(`http://127.0.0.1:${h.port}/api/sources`, {
    method: 'POST',
    headers: { 'content-type': 'application/json', origin: 'http://evil.example' },
    body: JSON.stringify({ file: { path: wav } }),
  });
  assert.equal(foreign.status, 400);
  await h.engine.restart();
  assert.equal((await h.call('GET', '/api/sources/src-1')).body.file.playing, false);
});

test(
  'attente TimoxVasio : réserver une fois et publier 8, 16 puis 8 entrées sans redémarrage',
  { timeout: 5000 },
  async (t) => {
    const reports = [];
    const prepared = [];
    let release;
    const timoxVasio = {
      ...fakeTimoxVasio(),
      prepareChannels: async (pid, inputs, outputs) => {
        assert.ok(pid > 0);
        prepared.push([inputs, outputs]);
        return true;
      },
      publishInputs: async (session) => {
        reports.push(session.sources.flatMap((source) => source.inputs.map((input) => input.first)));
        if (reports.length === 1)
          await new Promise((resolve) => {
            release = resolve;
          });
      },
      clearRouting: () => release?.(),
    };
    const h = await startHarness({ running: false, engineOptions: { timoxVasio, fixedInputChannels: null } });
    t.after(() => h.close());
    const add = (first) =>
      h.call('POST', '/api/sources', {
        inputs: [0, 2, 4, 6].map((offset) => ({ first: first + offset, width: 2 })),
      });
    assert.equal((await add(1)).status, 201);
    assert.equal((await h.call('POST', '/api/engine/start')).body.status, 'waitingTimox');
    assert.equal(h.engine.state().openInputChannels, 256);
    const extra = await add(9);
    assert.equal(extra.status, 201);
    const until = Date.now() + 2000;
    while (h.engine.state().status !== 'running' && Date.now() < until)
      await new Promise((resolve) => setTimeout(resolve, 10));
    assert.equal(h.engine.state().status, 'running');
    assert.equal(h.engine.state().openInputChannels, 256);
    assert.equal((await h.call('DELETE', `/api/sources/${extra.body.id}`)).status, 204);
    const last = await add(249);
    assert.equal(last.status, 201);
    assert.equal((await h.call('DELETE', '/api/sources/' + last.body.id)).status, 204);
    assert.equal(h.engine.state().status, 'running');
    assert.equal(h.langs.length, 1);
    assert.deepEqual(prepared, [[256, 8]]);
    assert.deepEqual(reports, [
      [1, 3, 5, 7],
      [1, 3, 5, 7, 9, 11, 13, 15],
      [1, 3, 5, 7],
      [1, 3, 5, 7, 249, 251, 253, 255],
      [1, 3, 5, 7],
    ]);
  },
);

test('une nouvelle publication reprend les routes en attente de confirmation', { timeout: 3000 }, async (t) => {
  let rejectFirst, confirm;
  const applied = [];
  const timoxVasio = {
    ...fakeTimoxVasio(),
    publishInputs: () =>
      new Promise((resolve, reject) => {
        if (!rejectFirst) {
          rejectFirst = reject;
          return;
        }
        rejectFirst(new Error('remplacée'));
        confirm = resolve;
      }),
    applyRoutes: async (session) => {
      applied.push(session.sources.length);
      return { feeds: {} };
    },
  };
  const h = await startHarness({ engineOptions: { timoxVasio } });
  t.after(() => h.close());
  const feed = { application: 'mixxx.exe', channel: 1 };
  assert.equal((await h.call('POST', '/api/sources', { inputs: [{ first: 1, width: 2, feed }] })).status, 201);
  assert.equal((await h.call('POST', '/api/sources', { inputs: [{ first: 3, width: 2 }] })).status, 201);
  assert.deepEqual(applied, [0]);
  confirm();
  await new Promise(setImmediate);
  assert.deepEqual(applied, [0, 2]);
});

test('une nouvelle destination reprend une confirmation refusée', async (t) => {
  let attempts = 0;
  const routes = [];
  const timoxVasio = {
    ...fakeTimoxVasio(),
    publishInputs: async () => {
      if (++attempts === 1) throw new Error('refus');
    },
    physicalOutputs: async () => ({
      driverId: 'rme',
      driverName: 'RME',
      pairs: [{ endpointId: 'physical:rme:output:1', name: 'Out 1 / Out 2', channels: [1, 2] }],
    }),
    applyRoutes: async (session) => {
      routes.push(session.outputDestinations.master);
      return { feeds: {} };
    },
  };
  const h = await startHarness({ engineOptions: { timoxVasio } });
  t.after(() => h.close());
  assert.equal((await h.call('POST', '/api/sources', { inputs: [{ first: 1, width: 2 }] })).status, 201);
  await new Promise(setImmediate);
  assert.equal(attempts, 1);
  assert.equal(
    (await h.call('PUT', '/api/outputs/master/destination', { endpointId: 'physical:rme:output:1' })).status,
    200,
  );
  await new Promise(setImmediate);
  assert.equal(attempts, 2);
  assert.deepEqual(routes, [null, 'physical:rme:output:1']);
});

test(
  'Traktor et Mixxx : réenregistrer sans effet, déplacer une paire et réessayer après refus',
  { timeout: 6000 },
  async (t) => {
    const reports = [];
    let fail = false;
    const timoxVasio = {
      ...fakeTimoxVasio(),
      publishInputs: async (session) => {
        reports.push(session.sources.flatMap((s) => s.inputs.map((p) => p.first)));
        if (fail) throw new Error('publication refusée');
      },
    };
    const h = await startHarness({ engineOptions: { timoxVasio } });
    t.after(() => h.close());
    for (const [name, first] of [
      ['Traktor', 1],
      ['Mixxx', 9],
    ]) {
      assert.equal(
        (
          await h.call('POST', '/api/sources', {
            name,
            inputs: [0, 2, 4, 6].map((n) => ({ first: first + n, width: 2 })),
          })
        ).status,
        201,
      );
    }
    const save = async (first) => {
      const { inputs, name } = h.engine.session().sources[1];
      inputs[3].first = first;
      const r = await h.call('PATCH', '/api/sources/src-2', { name, inputs });
      assert.equal(r.status, 200, JSON.stringify(r.body));
      assert.equal(r.body.inputs[3].first, first);
    };
    const writes = t.mock.method(h.store, 'save');
    const before = h.langs[0].commands().length;
    for (let i = 0; i < 5; i++) await save(15);
    assert.equal(h.langs[0].commands().length, before);
    assert.equal(reports.length, 2);
    assert.equal(writes.mock.callCount(), 0);
    await save(17);
    await save(17);
    fail = true;
    await save(15);
    await new Promise(setImmediate);
    fail = false;
    await save(15);
    await save(15);
    assert.deepEqual(
      reports.map((r) => r.at(-1)),
      [7, 15, 17, 15, 15],
    );
    assert.equal(writes.mock.callCount(), 2);
    assert.equal(h.langs.length, 1);
  },
);

test('un PATCH suivi du même PATCH répond même si la publication ASIO ne finit pas', { timeout: 5000 }, async (t) => {
  let finish;
  const timoxVasio = {
    ...fakeTimoxVasio(),
    publishInputs: async (session) => {
      if (session.sources[0]?.inputs[0].first === 9)
        await new Promise((resolve) => {
          finish = resolve;
        });
    },
  };
  const h = await startHarness({ engineOptions: { timoxVasio } });
  t.after(() => {
    finish?.();
    return h.close();
  });
  const created = await h.call('POST', '/api/sources', NEW);
  const inputs = [{ id: created.body.inputs[0].id, first: 9, width: 2 }];
  for (let i = 0; i < 3; i++) assert.equal((await h.call('PATCH', '/api/sources/src-1', { inputs })).status, 200);
  assert.equal(typeof finish, 'function');
});
