import test from 'node:test';
import assert from 'node:assert/strict';
import { startHarness, fakeTimoxVasio } from './helpers/api-harness.js';
import { assertModelsAvailable } from '../src/contract/models.js';
import { defaultOutput } from '../src/contract/schemas.js';

const COMP = { ...defaultOutput().compressor, inserted: true, model: 'FaustRMS', bypass: false };
const LIMITER = (extra) => ({ ...defaultOutput().limiter, enabled: true, ...extra });

test('assertModelsAvailable', () => {
  const outputs = { master: defaultOutput(), cue: defaultOutput() };
  assertModelsAvailable({ outputs }, { Compander: true, CompanderD: false, FaustRMS: false });
  outputs.cue.compressor.model = 'FaustRMS';
  assert.doesNotThrow(() => assertModelsAvailable(outputs, { Compander: true, FaustRMS: false }));
  outputs.cue.compressor.inserted = true;
  assert.throws(
    () => assertModelsAvailable(outputs, { Compander: true, CompanderD: true, FaustRMS: false }),
    (e) => e.code === 'MODEL_UNAVAILABLE' && e.status === 409,
  );
});

test('compresseur FaustRMS indisponible : 409 et état inchangé', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const before = (await h.call('GET', '/api/state')).body.outputs;
  const r = await h.call('PUT', '/api/outputs/master/compressor', COMP);
  assert.equal(r.status, 409);
  assert.equal(r.body.error.code, 'MODEL_UNAVAILABLE');
  assert.deepEqual((await h.call('GET', '/api/state')).body.outputs, before);
});

test('compresseur CompanderD disponible : 200 et Output confirmé', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const r = await h.call('PUT', '/api/outputs/master/compressor', { ...COMP, model: 'CompanderD' });
  assert.equal(r.status, 200);
  assert.equal(r.body.compressor.model, 'CompanderD');
  assert.match(
    h.langs[0].commands().at(-1),
    /~mxOutputApply\.\(\\master, \[\(op: \\(create|replace), key: \\compressor, def: \\mx_output_companderD, /,
  );
});

test('étage de sortie : validation, sortie inconnue, moteur arrêté', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  assert.equal((await h.call('PUT', '/api/outputs/master/limiter', LIMITER({ ceilingDb: -1, x: 1 }))).status, 400);
  assert.equal((await h.call('PUT', '/api/outputs/master/nope', {})).status, 404);
  assert.equal((await h.call('PUT', '/api/outputs/aux/limiter', LIMITER({ ceilingDb: -1 }))).status, 404);
  const ok = await h.call('PUT', '/api/outputs/cue/limiter', LIMITER({ ceilingDb: -3 }));
  assert.equal(ok.status, 200);
  assert.deepEqual(ok.body.limiter, LIMITER({ ceilingDb: -3 }));
  const g = await startHarness({ running: false });
  t.after(() => g.close());
  assert.equal(
    (await g.call('PUT', '/api/outputs/cue/limiter', LIMITER({ ceilingDb: -3 }))).body.error.code,
    'ENGINE_NOT_RUNNING',
  );
});

test('POST cue/copy-master', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.call('PUT', '/api/outputs/master/limiter', LIMITER({ ceilingDb: -6 }));
  const r = await h.call('POST', '/api/outputs/cue/copy-master');
  assert.equal(r.status, 200);
  assert.deepEqual(r.body.limiter, LIMITER({ ceilingDb: -6 }));
  assert.deepEqual((await h.call('GET', '/api/state')).body.outputs.cue, r.body);
});

test('processing-graph : étages ordonnés, modèle demandé et chargé', async (t) => {
  let observed = [];
  const h = await startHarness({
    lang: {
      reply: (code) => (code.includes('~mxProcessingModelSnapshot') ? JSON.stringify(observed) : undefined),
    },
  });
  t.after(() => h.close());
  const r = await h.call('GET', '/api/outputs/master/processing-graph');
  assert.equal(r.status, 200);
  assert.deepEqual(
    r.body.map((s) => s.stage),
    ['infraHpf', 'sideHpf', 'eq', 'mix', 'clipper', 'compressor', 'limiter'],
  );
  const comp = r.body.find((s) => s.stage === 'compressor');
  assert.equal(comp.requestedModel, 'Compander');
  assert.equal(comp.loadedModel, null);
  const stage = { ...defaultOutput().compressor, inserted: true };
  assert.equal((await h.call('PUT', '/api/outputs/master/compressor', stage)).status, 200);
  observed = [['master', 'compressor', 'mx_output_compander']];
  const active = await h.call('GET', '/api/outputs/master/processing-graph');
  assert.equal(active.body.find((s) => s.stage === 'compressor').loadedModel, 'Compander');
  assert.equal((await h.call('GET', '/api/outputs/aux/processing-graph')).status, 404);
});

test('modèle stocké indisponible : PUT eq réussit, PUT compressor FaustRMS refusé', async (t) => {
  const h = await startHarness({ lang: { faustRMS: true } });
  t.after(() => h.close());
  assert.equal((await h.call('PUT', '/api/outputs/master/compressor', { ...COMP, inserted: false })).status, 200);
  h.lang.faustRMS = false;
  await h.call('POST', '/api/engine/restart');
  assert.equal(h.engine.state().models.FaustRMS, false);
  const eq = await h.call('PUT', '/api/outputs/master/eq', { ...defaultOutput().eq, low: 0.4, mid: 0.5, high: 0.6 });
  assert.equal(eq.status, 200);
  assert.equal((await h.call('PUT', '/api/outputs/master/compressor', COMP)).body.error.code, 'MODEL_UNAVAILABLE');
});

test('anciens champs refusés (400 VALIDATION) : ceilingDb du clipper, ratio, makeupDb, champs incomplets', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const d = defaultOutput();
  const rejected = async (stage, body) => {
    const r = await h.call('PUT', `/api/outputs/master/${stage}`, body);
    assert.equal(r.status, 400, `${stage} ${JSON.stringify(body)}`);
    assert.equal(r.body.error.code, 'VALIDATION');
  };
  await rejected('clipper', { enabled: true, ceilingDb: -3 }); // ancien contrat : plafond symétrique en dB
  await rejected('clipper', { ...d.clipper, ceilingDb: -3 });
  await rejected('clipper', { ...d.clipper, lo: 0.5, hi: -0.5 }); // lo doit être inférieur à hi (Clip.schelp)
  await rejected('limiter', { enabled: true, ceilingDb: -3 }); // durMs manquant : objet complet exigé
  await rejected('limiter', { ...d.limiter, durMs: 51 });
  await rejected('compressor', { ...d.compressor, ratio: 4 });
  await rejected('compressor', { ...d.compressor, makeupDb: 0 });
  await rejected('infraHpf', { enabled: true, hz: 30 }); // mul, add, controlLag manquants
  await rejected('eq', { low: 0.5, mid: 0.5, high: 0.5 });
  await rejected('mix', { volume: 1 });
  const ok = await h.call('PUT', '/api/outputs/master/clipper', { ...d.clipper, enabled: true, lo: -0.5, hi: 0.5 });
  assert.equal(ok.status, 200);
  assert.deepEqual(ok.body.clipper, { ...d.clipper, enabled: true, lo: -0.5, hi: 0.5 });
  assert.match(
    h.langs[0].commands().at(-1),
    /~mxOutputApply\.\(\\master, \[\(op: \\set, key: \\base, controls: \(clipperEnabled: 1, clipperLo: -0\.5, clipperHi: 0\.5, /,
  );
});

test("RAZ d'un étage de sortie et de toute la sortie, volume compris", async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const D = defaultOutput();
  await h.call('PUT', '/api/outputs/master/limiter', { ...D.limiter, inserted: true, ceilingDb: -6 });
  await h.call('PUT', '/api/outputs/master/mix', { ...D.mix, volume: 0.2 });
  const r = await h.call('POST', '/api/outputs/master/limiter/reset');
  assert.equal(r.status, 200);
  assert.deepEqual(r.body.limiter, D.limiter);
  assert.equal(r.body.mix.volume, 0.2);
  assert.match(h.langs[0].commands().at(-1), /~mxOutputApply\.\(\\master, \[\(op: \\free, key: \\limiter\)\]/);
  const all = await h.call('POST', '/api/outputs/master/reset');
  assert.equal(all.status, 200);
  assert.deepEqual(all.body, D);
  // Seul le volume restait à rétablir : un réglage de la base.
  assert.match(
    h.langs[0].commands().at(-1),
    /~mxOutputApply\.\(\\master, \[\(op: \\set, key: \\base, controls: \(mixVolume: 1, mixControlLag: 0\)\)\]/,
  );
  assert.equal((await h.call('POST', '/api/outputs/side/reset')).status, 404);
  assert.equal((await h.call('POST', '/api/outputs/master/nope/reset')).status, 404);
});

test('paire physique de Master : enregistrée, routée au démarrage et à chaque changement', async (t) => {
  const applied = [];
  const timoxVasio = {
    ...fakeTimoxVasio(),
    physicalOutputs: async () => ({
      driverId: 'rme',
      driverName: 'RME',
      pairs: [{ endpointId: 'physical:rme:output:1', name: 'Out 1 / Out 2', channels: [1, 2] }],
    }),
    applyOutputRoutes: async (session, pid) => {
      applied.push([session.outputDestinations.master, session.outputChannels.master, pid]);
      return { master: session.outputDestinations.master ? 'routed' : 'unassigned', cue: 'unassigned' };
    },
  };
  const h = await startHarness({ engineOptions: { timoxVasio } });
  t.after(() => h.close());
  assert.deepEqual(applied, [[null, 1, 7003]]);
  assert.equal((await h.call('GET', '/api/outputs/physical')).body.pairs[0].endpointId, 'physical:rme:output:1');
  assert.equal(
    (await h.call('PUT', '/api/outputs/master/destination', { endpointId: 'physical:rme:output:2' })).status,
    400,
  );
  const r = await h.call('PUT', '/api/outputs/master/destination', { endpointId: 'physical:rme:output:1' });
  assert.deepEqual(r.body, { endpointId: 'physical:rme:output:1' });
  await h.call('PUT', '/api/outputs/master/channels', { firstChannel: 5 });
  const until = Date.now() + 1000;
  while (applied.length < 3 && Date.now() < until) await new Promise((resolve) => setTimeout(resolve, 10));
  assert.deepEqual(applied.slice(1), [
    ['physical:rme:output:1', 1, 7003],
    ['physical:rme:output:1', 5, 7003],
  ]);
  const state = (await h.call('GET', '/api/state')).body;
  assert.deepEqual(state.outputDestinations, { master: 'physical:rme:output:1', cue: null });
  assert.deepEqual(state.engine.outputRouting, { master: 'routed', cue: 'unassigned', error: null });
});

test("routes de sortie refusées par TimoxVasio : le moteur tourne, l'erreur est exposée", async (t) => {
  const timoxVasio = {
    ...fakeTimoxVasio(),
    applyOutputRoutes: async () => {
      throw new Error('TimoxVasio a refusé les routes de sortie : INVALID_ROUTE_DIRECTION — x.');
    },
  };
  const h = await startHarness({ engineOptions: { timoxVasio } });
  t.after(() => h.close());
  const engine = (await h.call('GET', '/api/engine')).body;
  assert.equal(engine.status, 'running');
  assert.match(engine.outputRouting.error, /INVALID_ROUTE_DIRECTION/);
});
