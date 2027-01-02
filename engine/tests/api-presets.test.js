import { gunzipSync } from 'node:zlib';
import { createHash } from 'node:crypto';
import test from 'node:test';
import { WebSocket } from 'ws';
import { once } from 'node:events';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { startHarness, fakeTimoxVasio } from './helpers/api-harness.js';
import { WindowsAudio } from '../src/runtime/asio.js';
import { portableModel } from '../src/session/portable.js';
import {
  currentLayout,
  laneLayout,
  LayoutSave,
  migrateLayout,
  validatePortableLayout,
} from '../src/session/portable-layout.js';
import { portableSynthDefScript } from '../src/session/portable-graph.js';
import { GithubSettings } from '../src/session/github-settings.js';
import { graphConflict, graphWithValues } from '../src/session/portable-values.js';
import { storedSession } from '../src/session/session-lanes.js';
import { fourStereoSession } from '../src/session/dj-four.js';
import { emptySession } from '../src/session/session-model.js';
import { addLaneStep } from '../src/session/lane-steps.js';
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
  assert.equal((code.match(/masterSend: 1, cueOverride: 0/g) ?? []).length, 2);
  assert.doesNotMatch(code, /~mxSetLaneSends/);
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

test('Mix crée un modèle indépendant, quatre paires et deux traitements par platine', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const post = (path, body) => h.call('POST', '/api/presets' + path, body);
  const before = (await h.call('GET', '/api/state')).body;
  const saved = await post('', { name: 'Mix', template: 'fourStereo' });
  assert.equal(saved.status, 201, JSON.stringify(saved.body));
  assert.equal(saved.body.withOutputs, true);
  const copies = await Promise.all([
    post('', { name: 'Mix', template: 'fourStereo' }),
    post('', { name: 'Mix', template: 'fourStereo' }),
  ]);
  for (const copy of copies) {
    assert.equal(copy.status, 200);
    assert.deepEqual(copy.body, { ...saved.body, reused: true });
  }
  assert.equal((await h.call('GET', '/api/presets')).body.length, 1);
  assert.equal((await post('', { name: 'Deuxième mixeur', template: 'fourStereo' })).status, 201);
  assert.deepEqual(snapshot((await h.call('GET', '/api/state')).body), snapshot(before));
  const applied = await post('/' + saved.body.id + '/apply');
  assert.equal(applied.status, 200, JSON.stringify(applied.body).slice(0, 200));
  const session = h.store.load();
  assert.deepEqual(
    session.sources.map((s) => s.inputs.map((i) => [i.first, i.width])),
    [1, 3, 5, 7].map((n) => [[n, 2]]),
  );
  for (const source of session.sources) {
    assert.equal(source.processing.mix.volume, 1);
    assert.equal(source.processing.mix.cue, 0);
    const lane = session.lanes.find((l) => l.sourceId === source.id);
    assert.deepEqual(
      lane.steps.filter((s) => s.custom).map((s) => [s.variant.name, s.bypass]),
      [
        ['SC-DSP - DJ EQ 4', false],
        ['SC-DSP - DJ VCF', true],
      ],
    );
  }
});

test('Les modèles rétablissent les paires physiques et les déconnexions, les presets classiques les conservent', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const set = async (output, endpointId) =>
    assert.equal((await h.call('PUT', '/api/outputs/' + output + '/destination', { endpointId })).status, 200);
  const a = 'physical:rme:output:5',
    b = 'physical:rme:output:7';
  for (const template of ['session', 'fourStereo', undefined]) {
    await set('master', a);
    await set('cue', null);
    const saved = await h.call('POST', '/api/presets', { name: 'Sorties', template });
    assert.equal(saved.status, 201);
    const listed = (await h.call('GET', '/api/presets')).body.find((p) => p.id === saved.body.id);
    assert.equal(!!listed.withOutputs, !!template);
    await set('master', null);
    await set('cue', b);
    const applied = await h.call('POST', '/api/presets/' + saved.body.id + '/apply');
    assert.equal(applied.status, 200);
    assert.deepEqual(applied.body.outputDestinations, template ? { master: a, cue: null } : { master: null, cue: b });
  }
});

test('Mixeur par paires : entrée séparée par tranche vers le même Master, départs Cue indépendants', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const post = (body) => h.call('POST', '/api/presets', body);
  const { a, b } = await sessionWithAB(h);
  const pairs = [13, 9, 11, 15];
  const src = await h.call('POST', '/api/sources', {
    name: 'Mix',
    inputs: pairs.map((first) => ({ first, width: 2, name: 'DJ ' + first })),
  });
  assert.equal(src.status, 201, JSON.stringify(src.body).slice(0, 200));
  const before = h.store.load();
  const model = { name: 'DJ', template: 'pairStrips' };
  for (const sourceId of [undefined, a.id, b.id, 'absente'])
    assert.equal((await post({ ...model, sourceId })).status, 400);
  const saved = await post({ ...model, sourceId: src.body.id });
  assert.equal(saved.status, 201, JSON.stringify(saved.body));
  const repeated = await post({ ...model, sourceId: src.body.id });
  assert.equal(repeated.status, 200);
  assert.equal(repeated.body.id, saved.body.id);
  assert.equal(repeated.body.reused, true);
  assert.deepEqual(h.store.load(), before);
  const applied = await h.call('POST', '/api/presets/' + saved.body.id + '/apply');
  assert.equal(applied.status, 200, JSON.stringify(applied.body).slice(0, 200));
  const session = h.store.load();
  assert.equal(session.sources.length, 6);
  assert.deepEqual(session.sources.slice(0, 2), before.sources.slice(0, 2));
  assert.deepEqual(session.outputChannels, before.outputChannels);
  assert.deepEqual(session.outputs, before.outputs);
  const strips = session.sources.slice(2);
  assert.deepEqual(
    strips.map((s) => s.firstChannel),
    pairs,
  );
  for (const source of strips) {
    assert.equal(source.name, 'DJ ' + source.firstChannel);
    assert.equal(source.width, 2);
    assert.equal(source.processing.input.gain, 1);
    assert.equal(source.processing.mix.volume, 1);
    const lane = session.lanes.find((l) => l.sourceId === source.id);
    assert.deepEqual(
      lane.steps.filter((s) => s.custom).map((s) => s.variant.name),
      ['SC-DSP - DJ EQ 4', 'SC-DSP - DJ VCF'],
    );
    assert.deepEqual(
      lane.destinations.map((d) => [d.laneId, d.mute]),
      [
        ['lane-master', false],
        ['lane-cue', true],
      ],
    );
  }
  const changed = await h.call('PUT', '/api/sources/' + strips[1].id + '/processing/mix', {
    ...strips[1].processing.mix,
    volume: 0.4,
    cue: 0.6,
  });
  assert.equal(changed.status, 200);
  assert.deepEqual(
    h.store
      .load()
      .sources.slice(2)
      .map((s) => s.processing.mix.volume),
    [1, 0.4, 1, 1],
  );
  assert.deepEqual(
    h.store
      .load()
      .sources.slice(2)
      .map((s) => s.processing.mix.cue > 0),
    [false, true, false, false],
  );
});

test('Modèle avec spectrogrammes sur les quatre paires séparées, sur la somme et sur le Master', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.sourceWithStages({ firstChannel: 9, width: 8 });
  const lane = (await h.call('GET', '/api/lanes')).body.find((l) => l.kind === 'source');
  const edit = await h.call('PATCH', '/api/lanes/' + lane.id + '/steps/' + lane.steps[0].id, {
    revision: lane.revision,
    pairRouting: { mode: 'separate', gain: 'unity' },
  });
  assert.equal(edit.status, 200);
  const steps = edit.body.lane.steps;
  const probes = steps
    .find((s) => s.mode === 'pairs')
    .bands.map((b) => ({ point: b.laneId + '@entry', mode: 'history', fields: ['peakDb', 'dcOffset'] }));
  assert.equal(probes.length, 4);
  probes.push(
    {
      point: lane.id + '@' + steps.find((s) => s.type === 'sum').id,
      mode: 'spectrum',
      channels: { first: 1, width: 2 },
    },
    { point: 'lane-master@entry', mode: 'history', channels: 'all', fields: [] },
  );
  const save = async (points) =>
    h.call('POST', '/api/presets', { name: 'Mesures', template: 'session', probes: points });
  const model = await save([...probes, { point: 'ancien@entry', mode: 'history' }]);
  assert.equal(model.status, 201, JSON.stringify(model.body));
  assert.deepEqual(model.body.omittedProbes, ['ancien@entry']);
  assert.deepEqual(JSON.parse(fs.readFileSync(h.presets.fileOf(model.body.id), 'utf8')).probes, probes);
  const preview = (await h.call('GET', '/api/models/' + model.body.id)).body;
  assert.deepEqual(preview.omittedMeasures, []);
  const ui = preview.proposal.interface;
  assert.equal(
    Object.values(ui.probes)
      .flat()
      .filter((x) => x.startsWith('entry:')).length,
    5,
  );
  assert.equal(Object.values(ui.probeModes.s0).filter((x) => x === 'spectrum').length, 1);
  assert.deepEqual(preview.maquette.layout.interface.probes, ui.probes);
  const modelPath = '/api/models/' + model.body.id;
  const proposal = structuredClone(preview.maquette);
  proposal.layout.interface.pages = {
    2: { elements: { '#1': { kind: 'spectrogram', lane: 's0', at: ui.probes.s0[1] } } },
  };
  const stored = await h.call('PUT', modelPath + '/layout', proposal);
  assert.equal(stored.status, 200, JSON.stringify(stored.body));
  const reopened = (await h.call('GET', modelPath)).body.maquette;
  assert.deepEqual(reopened.layout, proposal.layout);
  const exported = await h.call('POST', modelPath + '/export', {
    revision: reopened.revision,
    layoutRevision: reopened.layoutRevision,
  });
  assert.equal(exported.status, 200, JSON.stringify(exported.body.problems));
  assert.deepEqual(exported.body.layout, proposal.layout);
  const empty = await save([]);
  const load = async (row) => (await h.call('POST', '/api/presets/' + row.body.id + '/apply')).body;
  const ws = new WebSocket('ws://127.0.0.1:' + h.port + '/api/ws');
  const received = [];
  ws.on('message', (raw) => {
    const message = JSON.parse(String(raw));
    if (message.type === 'modelProbes') received.push(message.data.probes);
  });
  try {
    await once(ws, 'open');
    assert.deepEqual((await load(empty)).probes, []);
    assert.deepEqual((await load(model)).probes, probes);
    const legacy = await h.call('POST', '/api/presets', { name: 'Classique' });
    assert.equal((await load(legacy)).probes, undefined);
    const pong = once(ws, 'pong', { signal: AbortSignal.timeout(5000) });
    ws.ping();
    await pong;
    assert.deepEqual(received, [[], probes]);
  } finally {
    ws.close();
  }

  assert.equal((await save([probes[0], probes[0]])).status, 400);
  assert.equal((await save([{ point: 'lane-master@entry', mode: 'unknown' }])).status, 400);
});

// Programme d'un couloir du graphe portable, sans les opérations de l'exécuteur.
const opsOf = (graph, predicate) => graph.lanes.find(predicate).ops;
const variantOp = (ops, suffix) => ops.find((op) => op.familyName?.endsWith(suffix));
const variantValue = (op, name) => op.args[op.controls.find((c) => c.label === name).control];

test('Console portable : lire le modèle enregistré sans modifier la session ni envoyer de code', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const before = h.store.load();
  const saved = await h.call('POST', '/api/presets', { name: 'Mes platines', template: 'fourStereo' });
  const id = saved.body.id,
    file = h.presets.fileOf(id);
  const model = JSON.parse(fs.readFileSync(file));
  const get = () => h.call('GET', '/api/presets/' + id + '/portable');
  const edit = async () => {
    fs.writeFileSync(file, JSON.stringify(model));
    return get();
  };
  const first = await get();
  assert.equal(first.status, 200, JSON.stringify(first.body));
  const { graph } = first.body;
  assert.equal(graph.format, 'scmixer.graph.v1');
  assert.deepEqual(
    graph.lanes.filter((l) => l.kind === 'source').map((l) => l.inputs),
    [
      [1, 2],
      [3, 4],
      [5, 6],
      [7, 8],
    ],
  );
  assert.deepEqual(
    graph.lanes.filter((l) => l.kind === 'output').map((l) => [l.outputId, l.physical]),
    [
      ['master', 1],
      ['cue', 3],
    ],
  );
  assert.deepEqual(graph.order.slice(-2), ['lane-master', 'lane-cue']);
  assert.match(first.body.revision, /^[a-f0-9]{64}$/);
  assert.equal((await get()).body.revision, first.body.revision);
  const eq = opsOf(graph, (l) => l.outputId === 'master').find((op) => op.kind === 'outputEq');
  assert.equal(eq.args.eqHighFreq, 8000);
  assert.equal(eq.args.eqLowFreq, 200);
  // Chaque SynthDef n'est construite qu'une fois pour tous les couloirs de même largeur.
  assert.equal(new Set(graph.defs.map((d) => d.name)).size, graph.defs.length);
  const lane = model.content.lanes[0];
  lane.steps[1].variant.values = { bassDb: -8 };
  lane.steps[2].bypass = false;
  lane.destinations[1].mute = false;
  lane.steps.at(-1).settings.volume = 0.5;
  const result = await edit();
  assert.equal(result.status, 200, JSON.stringify(result.body));
  assert.notEqual(result.body.revision, first.body.revision);
  const ops = opsOf(result.body.graph, (l) => l.sourceId === lane.sourceId);
  assert.equal(variantValue(variantOp(ops, 'DJ EQ 4'), 'bassDb'), -8);
  assert.equal(variantOp(ops, 'DJ VCF').bypass, undefined);
  assert.equal(ops.find((op) => op.kind === 'mix').args.volume, 0.5);
  assert.deepEqual(
    result.body.graph.lanes[0].destinations.map((d) => d.mute),
    [false, false],
  );
  // Seule la formule validée transporte la variante : aucun code SuperCollider dans le graphe.
  assert.doesNotMatch(JSON.stringify(result.body), /SynthDef|ReplaceOut|NamedControl/);
  lane.mute = true;
  const master = model.content.lanes.find((l) => l.outputId === 'master');
  master.mute = true;
  const muted = (await edit()).body.graph;
  assert.equal(muted.lanes[0].mute, true);
  assert.equal(muted.lanes.find((l) => l.outputId === 'master').mute, true);
  assert.equal(muted.lanes.find((l) => l.outputId === 'cue').mute, undefined);
  master.solo = true;
  assert.match((await edit()).body.error.message, /Solo/);
  master.solo = false;
  // Une étape limitée à une voie reste dans le graphe avec ses canaux.
  lane.steps[1].channels = { first: 2, width: 1 };
  const narrow = await edit();
  assert.equal(narrow.status, 200, JSON.stringify(narrow.body));
  const narrowOp = variantOp(
    opsOf(narrow.body.graph, (l) => l.sourceId === lane.sourceId),
    'DJ EQ 4',
  );
  assert.deepEqual([narrowOp.args.mxFirst, narrowOp.args.mxCount], [1, 1]);
  lane.steps[1].channels = { first: 1, width: 2 };
  lane.steps[0].settings.dcBlock = true;
  const dc = (await edit()).body.graph;
  assert.equal(opsOf(dc, (l) => l.sourceId === lane.sourceId).find((op) => op.kind === 'inputGain').args.dcBlock, 1);
  lane.steps[0].settings.dcBlock = false;
  lane.steps[1].variant.formula = 'input';
  assert.equal((await edit()).status, 400);
  assert.deepEqual(h.store.load(), before);
});

test('Maquette Mixer : compresseurs par platine, entrées groupées et paires séparées', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const post = (body) => h.call('POST', '/api/presets', body);
  const portable = async (id) => {
    const result = await h.call('GET', '/api/presets/' + id + '/portable');
    assert.equal(result.status, 200, JSON.stringify(result.body));
    return result.body.graph;
  };
  const stock = await post({ name: 'Mix · 4 platines', template: 'fourStereo' });
  assert.equal(stock.status, 201);
  assert.equal((await h.call('POST', '/api/presets/' + stock.body.id + '/apply')).status, 200);
  const lanes = (await h.call('GET', '/api/lanes')).body.filter((lane) => lane.kind === 'source');
  assert.equal(lanes.length, 4);
  for (const lane of lanes) {
    const after = lane.steps.find((step) => step.variant?.name.endsWith('DJ VCF')).id;
    const added = await h.call('POST', '/api/lanes/' + lane.id + '/steps', {
      revision: lane.revision,
      type: 'processing',
      stage: 'bandCompressor',
      after,
    });
    assert.equal(added.status, 200, JSON.stringify(added.body));
  }
  const edited = await post({ name: 'Quatre compresseurs', template: 'session' });
  const four = await portable(edited.body.id);
  assert.deepEqual(
    four.lanes.filter((l) => l.kind === 'source').map((l) => l.ops.filter((op) => op.kind === 'dyn').length),
    [1, 1, 1, 1],
  );
  const dyn = four.lanes[0].ops.find((op) => op.kind === 'dyn');
  assert.equal(dyn.family, 'bandCompressor');
  assert.ok(dyn.controls.some((c) => c.control === 'lowThresholdDb'));

  for (const { id } of h.store.load().sources) assert.equal((await h.call('DELETE', '/api/sources/' + id)).status, 204);
  const source = await h.call('POST', '/api/sources', {
    name: 'Mix groupé',
    inputs: [9, 11, 13, 15].map((first) => ({ first, width: 2 })),
  });
  assert.equal(source.status, 201);
  // Une source de huit voies forme une seule tranche : le portable suit le routage du modèle.
  const grouped = await post({ name: 'Groupé', template: 'session' });
  const wide = await portable(grouped.body.id);
  const wideLane = wide.lanes.find((l) => l.sourceId === source.body.id);
  assert.equal(wideLane.width, 8);
  assert.deepEqual(wideLane.inputs, [9, 10, 11, 12, 13, 14, 15, 16]);
  assert.ok(wide.defs.some((d) => d.name === 'mx_mix_8'));
  const root = (await h.call('GET', '/api/lanes')).body.find((lane) => lane.sourceId === source.body.id);
  const split = await h.call('PATCH', '/api/lanes/' + root.id + '/steps/' + root.steps[0].id, {
    revision: root.revision,
    pairRouting: { mode: 'separate', gain: 'unity' },
  });
  assert.equal(split.status, 200);
  const firstPair = split.body.lane.steps.find((step) => step.mode === 'pairs').bands[0].laneId;
  const branch = (await h.call('GET', '/api/lanes/' + firstPair)).body;
  const compressor = await h.call('POST', '/api/lanes/' + firstPair + '/steps', {
    revision: branch.revision,
    type: 'processing',
    stage: 'bandCompressor',
  });
  assert.equal(compressor.status, 200);
  const separated = await post({ name: 'Quatre branches stéréo', template: 'session' });
  const pairs = (await portable(separated.body.id)).lanes.find((l) => l.sourceId === source.body.id);
  assert.deepEqual(
    pairs.ops.filter((op) => op.kind === 'laneTap' && op.args?.pairIndex > 0).map((op) => op.args.pairIndex),
    [1, 2, 3, 4, 1],
  );
  assert.ok(pairs.ops.some((op) => op.kind === 'dyn' && op.bus > 0));
  assert.equal(pairs.ops.filter((op) => op.kind === 'laneSum').length, 3);
  // Une colonne par paire dans le portable : bus de la branche et gain de sommation qui porte son niveau.
  assert.equal(pairs.bands.length, 4);
  for (const band of pairs.bands) {
    const sum = pairs.ops[band.gain.op];
    assert.equal(sum.kind, 'laneSum');
    assert.ok(band.gain.control in sum.args);
    assert.ok(pairs.ops.some((op) => op.bus === band.bus));
  }
  const separatedModel = (await h.call('GET', '/api/presets/' + separated.body.id + '/portable')).body;
  assert.ok(separatedModel.bricks.some((f) => f.id === 'band' && f.params[0].key === 'band.level'));
  const review = (await h.call('GET', '/api/presets/' + separated.body.id + '/mixer-preview')).body;
  assert.deepEqual(
    review.columns.map(({ first }) => first),
    [9],
  );
  assert.equal(review.problems, undefined);
  const live = (await h.call('GET', '/api/state')).body.engine.mixerCheck;
  assert.deepEqual(live, { strips: 1, problems: [] });
});

test('Maquette : nombre de tranches réel et ordre des effets conservé dans le graphe', () => {
  const snapshot = storedSession(fourStereoSession(emptySession()));
  const source = snapshot.sources[0];
  const lane = snapshot.lanes.find(({ sourceId }) => sourceId === source.id);
  const eq = lane.steps.find((step) => step.variant?.name.endsWith('DJ EQ 4'));
  const vcf = lane.steps.find((step) => step.variant?.name.endsWith('DJ VCF'));
  vcf.variant.values = { bandMix: 0.6, sweepOct: 2 };
  lane.steps[0].settings.dcBlock = true;
  lane.steps[0].settings.mul = 2.24;
  lane.steps[0].settings.add = -0.125;
  lane.steps.at(-1).settings.controlLag = 2;
  const fixedEq = structuredClone(eq);
  fixedEq.id = 'second-eq';
  fixedEq.variant.values = { bassDb: -6 };
  lane.steps = [lane.steps[0], vcf, eq, fixedEq, lane.steps.at(-1)];
  const outputs = snapshot.lanes.filter((l) => l.kind === 'output');
  const model = (count) =>
    portableModel({
      content: {
        ...snapshot,
        sources: snapshot.sources.slice(0, count),
        lanes: [...snapshot.lanes.filter((l) => l.kind === 'source').slice(0, count), ...outputs],
      },
    });
  for (const count of [1, 2, 3]) {
    const { graph } = model(count);
    assert.equal(graph.lanes.filter((l) => l.kind === 'source').length, count);
    assert.equal(graph.lanes.length, count + 2);
  }
  const { graph, bricks } = model(1);
  const ops = graph.lanes[0].ops;
  // Sans étage fixe intermédiaire, le gain d'entrée suit la lecture, puis les étapes dans l'ordre du couloir
  // (même règle que sourcePlan dans lane-plan.js).
  assert.deepEqual(
    ops.map((op) => op.familyName ?? op.kind),
    ['input', 'Entrée', 'SC-DSP - DJ VCF', 'SC-DSP - DJ EQ 4', 'SC-DSP - DJ EQ 4', 'Mix'],
  );
  assert.equal(variantValue(ops[4], 'bassDb'), -6);
  assert.equal(ops[3].def, ops[4].def);
  assert.deepEqual([ops[0].args.mul, ops[0].args.add], [2.24, -0.125]);
  assert.equal(ops[1].args.dcBlock, 1);
  assert.equal(ops[5].args.controlLag, 2);
  assert.ok(bricks.find((f) => f.id === 'mix').params.some((p) => p.key === 'mix.cue'));
  assert.equal(bricks.find((f) => f.id === 'input').movable, true);
  assert.equal(bricks.find((f) => f.id === 'mix').movable, true);
  assert.equal(bricks.find((f) => f.id === 'output.mix').movable, true);
  assert.equal(bricks.find((f) => f.id === 'output.eq').movable, false);
});

test('Portable : répartiteur contourné, côtés des voies au Mix, réglages figés à la compilation', () => {
  const snapshot = storedSession(fourStereoSession(emptySession()));
  const source = snapshot.sources[0];
  // Une entrée mono suivie d'une paire : mêmes côtés que mixSides dans le moteur.
  source.inputs = [
    { first: 1, width: 1 },
    { first: 2, width: 2 },
  ];
  source.width = 3;
  const lane = snapshot.lanes.find(({ sourceId }) => sourceId === source.id);
  const pitch = lane.steps.find((step) => step.stage === 'pitch');
  pitch.bypass = false;
  pitch.settings = { ...pitch.settings, inserted: true };
  lane.steps.splice(1, 0, {
    id: 'copy-off',
    type: 'splitter',
    mode: 'copy',
    bypass: true,
    bands: [],
  });
  const outputs = snapshot.lanes.filter((l) => l.kind === 'output');
  const content = { ...snapshot, sources: [source], lanes: [lane, ...outputs] };
  const { graph } = portableModel({ content });
  const ops = graph.lanes[0].ops;
  const mix = ops.find((op) => op.kind === 'mix');
  assert.deepEqual(
    [0, 1, 2].map((i) => mix.args['pairSide' + i]),
    [0, -1, 1],
  );
  // Un répartiteur contourné disparaît du programme, comme dans scsynth.
  assert.ok(!ops.some((op) => op.kind === 'laneTap' || op.kind === 'laneSum'));
  // Fenêtre et dispersions du PitchShift : constantes de la SynthDef portable, sans commande.
  const shift = ops.find((op) => op.kind === 'pitch');
  assert.ok(shift, JSON.stringify(ops.map((op) => op.kind)));
  for (const fixed of ['windowSize', 'pitchDispersion', 'timeDispersion'])
    assert.ok(!shift.controls.some((c) => c.control === fixed), fixed);
  assert.ok(graph.defs[shift.def].fixed?.windowSize > 0);
  // Conversion d'affichage : une fréquence 0..1 suit minHz et maxHz du même étage.
  const filters = ops.flatMap((op) => op.controls ?? []).filter((c) => c.display === 'linexp');
  for (const c of filters) assert.ok(c.minControl && c.maxControl);
  // Au-delà de 16 voies, la revue refuse le couloir (limite du générateur et de l'exécuteur).
  const wide = structuredClone(source);
  wide.inputs = [{ first: 1, width: 18 }];
  wide.width = 18;
  assert.throws(() => portableModel({ content: { ...content, sources: [wide] } }), /16 voies au plus/);
  // Plugin serveur MixetteFaustRMS : refusé à la revue plutôt qu'au build Windows.
  const master = structuredClone(outputs[0]);
  const compressor = master.steps.find((step) => step.stage === 'compressor');
  compressor.settings = { ...compressor.settings, inserted: true, model: 'FaustRMS' };
  assert.throws(
    () => portableModel({ content: { ...content, lanes: [lane, master, outputs[1]] } }),
    /FaustRMS non disponible/,
  );
});

test('Modèle JSON : maquette révisée, export validé et exécutable rattaché à la bonne révision', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const { body: created } = await h.call('POST', '/api/presets', { name: 'Mix', template: 'fourStereo' });
  assert.equal((await h.call('GET', '/api/models')).body[0].id, created.id);
  const events = [];
  const githubEvents = [];
  const ws = new WebSocket('ws://127.0.0.1:' + h.port + '/api/ws');
  t.after(() => ws.close());
  ws.on('message', (raw) => {
    const { type, data } = JSON.parse(String(raw));
    if (type === 'models.changed') events.push(data);
    if (type === 'github.changed') githubEvents.push(data);
  });
  await once(ws, 'open');
  const flushEvents = async () => {
    const pong = once(ws, 'pong', { signal: AbortSignal.timeout(5000) });
    ws.ping();
    await pong;
  };
  const modelPath = '/api/models/' + created.id;
  const { body: spec } = await h.call('GET', '/api/openapi.json');
  for (const route of [
    '/api/models',
    '/api/models/{id}',
    '/api/models/{id}/layout',
    '/api/models/{id}/export',
    '/api/models/{id}/build',
    '/api/models/{id}/executable',
  ]) {
    assert.ok(Object.values(spec.paths[route]).some((p) => p.tags?.includes('Modèles')));
  }
  const { body: model } = await h.call('GET', modelPath);
  const initial = model.maquette;
  const firstLane = model.graph.lanes.find((lane) => lane.sourceId === model.graph.sources[0].id);
  const variants = firstLane.steps.filter((step) => step.type === 'processing' && step.variant);
  assert.equal(variants.length, 2);
  assert.notEqual(variants[0].id, variants[1].id);
  assert.ok(variants.every((step) => step.model && step.settings));
  assert.equal(model.columns.length, 4);
  const family = (suffix) => model.bricks.find((f) => f.name.endsWith(suffix)).id;
  const eqId = family('DJ EQ 4'),
    vcfId = family('DJ VCF');
  assert.deepEqual(
    model.bricks.map(({ id }) => id),
    ['input', eqId, vcfId, 'mix', 'output.eq', 'output.mix'],
  );
  assert.deepEqual(model.bricks.find((brick) => brick.id === vcfId).params[0], {
    key: vcfId + '.active',
    name: 'Actif',
    brick: 'switch',
  });
  assert.ok(!model.bricks.find((brick) => brick.id === vcfId).params.some((p) => p.key === vcfId + '.enabled'));
  assert.equal(model.portableEq.controls.lowFreq.default, 200);
  // Un modèle sans maquette enregistrée : Entrée, un onglet par couloir, Sortie.
  const { interface: organized } = initial.layout;
  assert.equal(organized.tabs[0], 'Entrée');
  assert.equal(organized.tabs.at(-1), 'Sortie');
  assert.equal(organized.tabs.length, 6);
  assert.deepEqual(organized.dsp, { input: { tab: 1 } });
  assert.deepEqual(organized.blocks, {
    s0: { tab: 2 },
    s1: { tab: 3 },
    s2: { tab: 4 },
    s3: { tab: 5 },
    o0: { tab: 6 },
    o1: { tab: 6 },
  });
  assert.deepEqual(model.proposal, initial.layout);
  assert.equal(model.executable, null);
  const revisions = { revision: model.revision, layoutRevision: initial.layoutRevision };
  assert.equal((await h.call('POST', modelPath + '/export', revisions)).status, 400);
  const sourceLanes = model.portable.lanes.filter((lane) => lane.kind === 'source');
  const inputPoint = (lane) => 'op:' + lane.ops.find((op) => op.kind === 'input').id;
  const eqStep = sourceLanes[0].ops.find((op) => op.family === eqId);
  // A pre-contract maquette is obsolete even when the preset itself has not changed.
  const legacyRevision = createHash('sha256')
    .update(JSON.stringify(h.presets.get(created.id)))
    .digest('hex');
  h.presets.saveMixerLayout(created.id, {
    revision: legacyRevision,
    layoutRevision: 'a'.repeat(64),
    layout: { interface: { stacks: { s0: ['step2'] }, probes: { s0: [2] } } },
    icon: '',
  });
  assert.deepEqual((await h.call('GET', modelPath)).body.maquette, initial);
  const layout = {
    interface: {
      knob: 'ticks',
      theme: { name: 'Mer', font: 'Verdana', text: '#ffffff', surface: '#112233', track: '#334455', accent: '#55eeff' },
      stacks: { s0: ['mix', 'step:' + eqStep.id] },
      fader: 'wide',
      probe: 'spectrum',
      tabs: ['Filtre'],
      dsp: {
        [vcfId]: {
          tab: 1,
          knob: 'dots',
          label: 'Filtre DJ',
          color: '#ff8800',
          order: [vcfId + '.mxVar1'],
          scale: 'large',
          labelSize: 16,
          labelPlace: 'below',
          columns: 3,
          cells: { [vcfId + '.mxVar2']: 5, '#1': 6 },
          elements: {
            '#1': { text: 'Coupure · {tranche}', span: [2, 1], align: 'center' },
            '#2': { kind: 'meter', shape: 'needle', span: [1, 2] },
            '#3': { kind: 'pad', x: vcfId + '.mxVar0', y: 'mix.volume', text: 'Filtre et niveau', span: [2, 2] },
          },
        },
        'output.mix': { fader: 'led' },
      },
      constants: [eqId + '.mxVar1', 'input.dcBlock'],
      values: { [eqId + '.mxVar1']: -4.5, 'input.dcBlock': 1 },
      large: [vcfId + '.mxVar0', 'mix.balance'],
      sizes: { [vcfId + '.mxVar1']: 'wide' },
      shapes: { [vcfId + '.mxVar0']: 'needle', 'mix.volume': 'led', [eqId + '.active']: 'power' },
      probes: { s0: [inputPoint(sourceLanes[0]), 'end'], s1: [] },
      blocks: { s1: { tab: 1 } },
      pages: {
        1: {
          columns: 2,
          cells: { '#1': 1 },
          elements: {
            '#1': { text: 'Platine B' },
            '#2': { kind: 'meter', lane: 's1', at: inputPoint(sourceLanes[1]), shape: 'numeric' },
            '#3': { kind: 'meter', lane: 's1', at: inputPoint(sourceLanes[1]), shape: 'peak' },
            '#4': {
              kind: 'control',
              lane: 's1',
              op: sourceLanes[1].ops.find((op) => op.family === 'input').id,
              control: 'input.dcBlock',
              render: 'switch',
              shape: 'lamp',
            },
            '#5': { kind: 'meter', lane: 's1', at: inputPoint(sourceLanes[1]), shape: 'signal' },
            '#6': { kind: 'meter', lane: 's1', at: inputPoint(sourceLanes[1]), shape: 'clip' },
          },
        },
      },
      labelSize: 14,
      labels: { [eqId + '.mxVar0']: 'Basses', 'mix.volume': 'Volume' },
      sheets: false,
    },
  };
  const meterSpec = spec.components.schemas.PortableElements.additionalProperties.oneOf.find(
    (element) => element.properties.kind?.const === 'meter',
  );
  for (const key of ['#2', '#3', '#5', '#6'])
    assert.ok(meterSpec.properties.shape.enum.includes(layout.interface.pages[1].elements[key].shape));
  const draft = { ...revisions, layout, icon: '' };
  for (const bad of [
    { ...layout.interface, knob: 'dial' },
    { ...layout.interface, stacks: { s0: ['mix', 'mix'] } },
    { ...layout.interface, theme: { name: 'incomplet' } },
    { ...layout.interface, pages: { 0: { elements: { '#1': { kind: 'spectrogram', lane: 's0', shape: 'leds' } } } } },
    { ...layout.interface, dsp: { [vcfId]: { tab: 2 } } },
    { ...layout.interface, dsp: { 'output.limiter': { tab: 1 } } },
    { ...layout.interface, dsp: { 'output.eq': { tab: 1 } } },
    { ...layout.interface, dsp: { bandCompressor: { tab: 0 } } },
    { ...layout.interface, constants: [eqId + '.missing'] },
    { ...layout.interface, constants: ['bandCompressor.lowBypass'] },
    { ...layout.interface, constants: ['input.dcBlock', 'input.dcBlock'] },
    { ...layout.interface, tabs: ['Filtre', 'Filtre'] },
    { ...layout.interface, labels: { [eqId + '.missing']: 'Basses' } },
    { ...layout.interface, dsp: { [vcfId]: { color: 'orange' } } },
    { ...layout.interface, knob: 'knob' },
    { ...layout.interface, dsp: { 'output.eq': { label: 'EQ' } } },
    { ...layout.interface, dsp: { [vcfId]: { order: [vcfId + '.active'] } } },
    { ...layout.interface, dsp: { [vcfId]: { order: [eqId + '.mxVar0'] } } },
    { ...layout.interface, dsp: { [vcfId]: { order: [vcfId + '.mxVar0', vcfId + '.mxVar0'] } } },
    { ...layout.interface, dsp: { mix: { order: ['mix.volume'] } } },
    { ...layout.interface, dsp: { mix: { order: ['mix.mute'] } } },
    { ...layout.interface, dsp: { 'output.eq': { order: ['output.eq.eqLow'] } } },
    { ...layout.interface, large: ['mix.useSplay'] },
    { ...layout.interface, large: ['mix.volume'] },
    { ...layout.interface, large: ['output.eq.eqLow'] },
    { ...layout.interface, large: ['mix.balance', 'mix.balance'] },
    { ...layout.interface, values: { 'mix.volume': 0.5 } },
    { ...layout.interface, values: { [eqId + '.mxVar1']: 40 } },
    { ...layout.interface, values: { 'input.dcBlock': 0.5 } },
    { ...layout.interface, values: { [eqId + '.mxVar1']: '3' } },
    {
      ...layout.interface,
      constants: ['output.eq.eqLowMidFreq'],
      values: { 'output.eq.eqLowMidFreq': 5000 },
    },
    {
      ...layout.interface,
      constants: ['output.eq.eqBand1Notch', 'output.eq.eqBand1BandPass'],
      values: { 'output.eq.eqBand1Notch': 1, 'output.eq.eqBand1BandPass': 1 },
    },
    { ...layout.interface, sizes: { 'mix.balance': 'wide' } },
    { ...layout.interface, sizes: { 'mix.volume': 'wide' } },
    { ...layout.interface, sizes: { 'mix.spread': 'giant' } },
    { ...layout.interface, labelSize: 40 },
    { ...layout.interface, dsp: { [vcfId]: { columns: 9 } } },
    { ...layout.interface, dsp: { [vcfId]: { cells: { 'mix.balance': 1 } } } },
    { ...layout.interface, dsp: { [vcfId]: { rowHeights: { 0: 4 } } } },
    { ...layout.interface, dsp: { 'output.eq': { switch: 'key' } } },
    { ...layout.interface, switch: 'round' },
    { ...layout.interface, blocks: { s4: { color: '#ffffff' } } },
    { ...layout.interface, blocks: { 's0.b0': { label: 'Bande' } } },
    { ...layout.interface, blocks: { s0: { label: 'Tranche' } } },
    { ...layout.interface, pages: { 2: { columns: 2 } } },
    { ...layout.interface, pages: { 0: { cells: { o2: 1 } } } },
    { ...layout.interface, pages: { 0: { columns: 1, spans: { s0: [2, 1] } } } },
    { ...layout.interface, dsp: { 'output.eq': { labelSize: 14 } } },
    { ...layout.interface, shapes: { [vcfId + '.mxVar0']: 'led' } },
    { ...layout.interface, shapes: { 'output.eq.eqLow': 'needle' } },
    { ...layout.interface, shapes: { [vcfId + '.missing']: 'needle' } },
    { ...layout.interface, probes: { s9: ['end'] } },
    ...[
      { kind: 'meter' },
      { kind: 'meter', lane: 's9' },
      { kind: 'meter', lane: 's0', at: 'op:absent' },
      { kind: 'meter', lane: 's0', shape: 'round' },
      { kind: 'pad', lane: 's0', x: 'mix.volume' },
      { kind: 'pad', lane: 's0', x: 'mix.volume', y: 'mix.mute' },
      { kind: 'pad', lane: 's0', x: 'mix.volume', y: 'output.mix.mixVolume' },
      { kind: 'pad', lane: 'o0', x: 'output.eq.eqLow', y: 'output.mix.mixVolume' },
      { kind: 'clock', lane: 's0' },
    ].map((element) => ({ ...layout.interface, pages: { 1: { elements: { '#1': element } } } })),
    { ...layout.interface, dsp: { [vcfId]: { elements: { '#1': { kind: 'meter', lane: 's0' } } } } },
    { ...layout.interface, probes: { s0: ['op:absent'] } },
    { ...layout.interface, probes: { s0: [0] } },
    { ...layout.interface, stacks: { s0: ['step2'] } },
    { ...layout.interface, stacks: { s0: ['step:absent'] } },
    { ...layout.interface, probeModes: { s0: { 'op:absent': 'meter' } } },
    { ...layout.interface, probeModes: { s0: { 0: 'meter' } } },
    { ...layout.interface, probes: { s0: ['end', 'end'] } },
    { ...layout.interface, blocks: { s0: { tab: 2 } } },
    { ...layout.interface, pages: { 1: { columns: 1, elements: { '#1': { text: 'Large', span: [2, 1] } } } } },
    { ...layout.interface, pages: { 1: { elements: { '#1': { text: ' ' } } } } },
    { ...layout.interface, pages: { 1: { cells: { '#2': 1 } } } },
    { ...layout.interface, dsp: { 'output.eq': { elements: { '#1': { text: 'Titre' } } } } },
    { ...layout.interface, dsp: { 'output.eq': { columns: 2 } } },
  ]) {
    const refused = await h.call('PUT', modelPath + '/layout', { ...draft, layout: { ...layout, interface: bad } });
    assert.equal(refused.status, 400, JSON.stringify(bad));
  }
  for (const legacy of [{ console: true }, { studio: {} }, { touchosc: {} }, { labels: { gain: 'Trim' } }])
    assert.equal((await h.call('PUT', modelPath + '/layout', { ...draft, layout: legacy })).status, 400);
  const saved = await h.call('PUT', modelPath + '/layout', draft);
  assert.equal(saved.status, 200, JSON.stringify(saved.body));
  const reloaded = (await h.call('GET', modelPath)).body;
  assert.deepEqual(reloaded.maquette, saved.body);
  assert.equal(reloaded.eventRevision, 1);
  await flushEvents();
  assert.deepEqual(events, [{ id: created.id, revision: 1, maquette: saved.body, executable: null }]);
  assert.equal((await h.call('PUT', modelPath + '/layout', draft)).status, 409);
  assert.equal((await h.call('POST', modelPath + '/export', revisions)).status, 409);
  const latest = { ...revisions, layoutRevision: saved.body.layoutRevision };
  assert.equal((await h.call('POST', modelPath + '/export', { ...latest, vst3Name: 'Mix' })).status, 400);
  const exported = await h.call('POST', modelPath + '/export', latest);
  assert.equal(exported.status, 200, JSON.stringify(exported.body));
  assert.deepEqual(exported.body.model, { id: created.id, ...latest });
  assert.deepEqual(exported.body.layout, layout);
  assert.equal(exported.body.format, 'scmixer.mixer.v3');
  assert.equal(exported.body.graph.format, 'scmixer.graph.v1');
  assert.equal(exported.body.graph.lanes.length, 6);
  assert.equal(exported.body.graph.sources, undefined);
  // Les valeurs figées remplacent celles du graphe exporté, sur toutes les tranches ; le modèle garde les siennes.
  const argsOf = (graph, id) =>
    graph.lanes.flatMap((lane) => lane.ops.filter((op) => op.family === id)).map((op) => op.args);
  assert.deepEqual(
    argsOf(exported.body.graph, eqId).map((args) => args.mxVar1),
    [-4.5, -4.5, -4.5, -4.5],
  );
  assert.ok(argsOf(exported.body.graph, 'input').every((args) => args.dcBlock === 1));
  assert.ok(argsOf(reloaded.portable, eqId).every((args) => args.mxVar1 === 0));
  // Compilation lancée par le moteur : export compact dans l'entrée model du workflow, sans formulaire.
  const realFetch = globalThis.fetch;
  const sent = [];
  let reply = () => new Response(null, { status: 204 });
  globalThis.fetch = (url, options) => {
    if (!String(url).startsWith('https://api.github.com/')) return realFetch(url, options);
    sent.push({ url: String(url), options });
    return Promise.resolve(reply());
  };
  const token = process.env.SCMIXER_GITHUB_TOKEN;
  try {
    delete process.env.SCMIXER_GITHUB_TOKEN;
    // Sans variable d'environnement : réglages enregistrés depuis l'éditeur, jeton jamais renvoyé.
    const settings = await h.call('GET', '/api/github');
    assert.deepEqual(
      { ...settings.body, file: path.basename(settings.body.file) },
      {
        revision: 0,
        tokenSet: false,
        repository: 'timox/SCMixer',
        ref: 'main',
        runs: 'https://github.com/timox/SCMixer/actions/workflows/portable.yml',
        releases: 'https://github.com/timox/SCMixer/releases',
        official: true,
        environment: [],
        file: 'github.json',
      },
    );
    for (const bad of [{ token: 'a b' }, { repository: 'timox' }, { ref: '../main' }, { secret: 'x' }])
      assert.equal((await h.call('PUT', '/api/github', bad)).status, 400, JSON.stringify(bad));
    const stored = await h.call('PUT', '/api/github', { token: 'jeton_enregistre', repository: 'timox/Essai' });
    assert.equal(stored.body.tokenSet, true);
    // Les autres fenêtres l'apprennent par l'événement, jeton exclu.
    await flushEvents();
    assert.deepEqual(githubEvents, [{ id: 'github', ...stored.body }]);
    assert.ok(!JSON.stringify(stored.body).includes('jeton_enregistre'));
    if (process.platform !== 'win32') assert.equal(fs.statSync(settings.body.file).mode & 0o777, 0o600);
    assert.equal((await h.call('POST', modelPath + '/build', latest)).status, 202);
    assert.match(sent[0].url, /repos\/timox\/Essai\/actions/);
    assert.equal(sent[0].options.headers.Authorization, 'Bearer jeton_enregistre');
    assert.equal(stored.body.runs, 'https://github.com/timox/Essai/actions/workflows/portable.yml');
    // La destination affichée avant l'envoi n'est plus celle des réglages : rien ne part.
    sent.length = 0;
    const shown = { repository: 'timox/Essai', ref: 'main' };
    assert.equal((await h.call('POST', modelPath + '/build', { ...latest, target: shown })).status, 202);
    await h.call('PUT', '/api/github', { ref: 'essais' });
    const moved = await h.call('POST', modelPath + '/build', { ...latest, target: shown });
    assert.equal(moved.status, 409);
    assert.equal(moved.body.error.code, 'GITHUB_TARGET_CHANGED');
    assert.match(moved.body.error.message, /timox\/Essai, branche essais/);
    assert.equal(sent.length, 1);
    // La branche choisie part à la racine de la demande.
    assert.equal((await h.call('POST', modelPath + '/build', latest)).body.ref, 'essais');
    assert.equal(JSON.parse(sent[1].options.body).ref, 'essais');
    // Workflow absent d'une copie : l'erreur le dit, sans essayer un autre dépôt ni citer le jeton.
    sent.length = 0;
    reply = () => Response.json({ message: 'Not Found' }, { status: 404 });
    const absent = await h.call('POST', modelPath + '/build', latest);
    assert.equal(absent.status, 502);
    assert.match(absent.body.error.message, /404.*timox\/Essai contient \.github\/workflows\/portable\.yml/);
    assert.ok(!JSON.stringify(absent.body).includes('jeton_enregistre'));
    assert.deepEqual(
      sent.map(({ url }) => url),
      ['https://api.github.com/repos/timox/Essai/actions/workflows/portable.yml/dispatches'],
    );
    reply = () => new Response(null, { status: 204 });
    // Les variables d'environnement l'emportent, dépôt et branche compris.
    process.env.SCMIXER_GITHUB_REPO = 'timox/Autre';
    process.env.SCMIXER_GITHUB_REF = 'variable';
    const forced = (await h.call('GET', '/api/github')).body;
    assert.deepEqual([forced.repository, forced.ref], ['timox/Autre', 'variable']);
    assert.deepEqual(forced.environment, ['SCMIXER_GITHUB_REPO', 'SCMIXER_GITHUB_REF']);
    delete process.env.SCMIXER_GITHUB_REPO;
    delete process.env.SCMIXER_GITHUB_REF;
    await h.call('PUT', '/api/github', { ref: '' });
    // Un champ absent garde sa valeur, un champ vide l'efface.
    assert.equal((await h.call('PUT', '/api/github', { repository: '' })).body.tokenSet, true);
    assert.equal((await h.call('PUT', '/api/github', { token: '' })).body.tokenSet, false);
    assert.equal(fs.existsSync(settings.body.file), false);
    sent.length = 0;
    const missing = await h.call('POST', modelPath + '/build', latest);
    assert.equal(missing.status, 409);
    assert.equal(missing.body.error.code, 'GITHUB_TOKEN_MISSING');
    process.env.SCMIXER_GITHUB_TOKEN = 'jeton-test';
    assert.equal((await h.call('POST', modelPath + '/build', revisions)).status, 409);
    const built = await h.call('POST', modelPath + '/build', { ...latest, verifyAudio: true });
    assert.equal(built.status, 202, JSON.stringify(built.body));
    assert.match(built.body.request, /^scmixer-[0-9a-f]{8}$/);
    assert.equal(built.body.runs, 'https://github.com/timox/SCMixer/actions/workflows/portable.yml');
    assert.equal(sent.length, 1);
    assert.equal(sent[0].url, 'https://api.github.com/repos/timox/SCMixer/actions/workflows/portable.yml/dispatches');
    assert.equal(sent[0].options.headers.Authorization, 'Bearer jeton-test');
    const { ref, inputs } = JSON.parse(sent[0].options.body);
    assert.equal(ref, 'main');
    assert.equal(inputs.verify_audio, true);
    assert.equal(inputs.request, built.body.request);
    assert.ok(inputs.model.startsWith('scmixer.gz64:') && inputs.model.length < 60000);
    const unpacked = JSON.parse(gunzipSync(Buffer.from(inputs.model.slice(13), 'base64')).toString());
    assert.deepEqual(unpacked, exported.body);
    reply = () => Response.json({ message: 'Bad credentials' }, { status: 401 });
    const refused = await h.call('POST', modelPath + '/build', latest);
    assert.equal(refused.status, 502);
    assert.match(refused.body.error.message, /401 : Bad credentials.*Réglages GitHub/);
    assert.ok(!JSON.stringify(refused.body).includes('jeton-test'));
  } finally {
    globalThis.fetch = realFetch;
    if (token === undefined) delete process.env.SCMIXER_GITHUB_TOKEN;
    else process.env.SCMIXER_GITHUB_TOKEN = token;
  }
  const executable = {
    model: exported.body.model,
    run: '12345',
    version: '1.0.0-build.12',
    executable: 'SCMixer-Mix-1.0.0-build.12.exe',
  };
  assert.equal(
    (await h.call('PUT', modelPath + '/executable', { ...executable, model: { ...executable.model, id: 'preset-99' } }))
      .status,
    400,
  );
  assert.equal((await h.call('PUT', modelPath + '/executable', executable)).status, 200);
  assert.deepEqual((await h.call('GET', modelPath)).body.executable, { ...executable, current: true });
  await flushEvents();
  assert.deepEqual(events.at(-1).executable, { ...executable, current: true });
  const changed = await h.call('PUT', modelPath + '/layout', {
    ...draft,
    ...latest,
    layout: { ...layout, interface: { ...layout.interface, knob: 'blade' } },
  });
  assert.equal(changed.status, 200);
  assert.deepEqual((await h.call('GET', modelPath)).body.executable, { ...executable, current: false });
  await flushEvents();
  assert.deepEqual(events.at(-1).executable, { ...executable, current: false });
  assert.equal((await h.call('PUT', modelPath + '/executable', executable)).status, 409);
});

test('Destination des compilations : nouveau défaut, choix enregistrés intacts, retour volontaire', (t) => {
  const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'scmixer-github-'));
  t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
  const file = path.join(folder, 'github.json');
  const official = 'timox/SCMixer';
  const cases = [
    [undefined, {}, official, 'main'],
    [{ token: 'jeton' }, {}, official, 'main'],
    [{ token: 'jeton', repository: 'timox/SCMixer-Builder' }, {}, 'timox/SCMixer-Builder', 'main'],
    [{ repository: 'timox/SCMixer', ref: 'essais' }, {}, 'timox/SCMixer', 'essais'],
    [{ token: 'jeton', repository: 'prive/Copie', ref: 'atelier' }, {}, 'prive/Copie', 'atelier'],
    [{ ref: 'essais' }, {}, official, 'essais'],
    [{ ref: 'essais' }, { SCMIXER_GITHUB_REPO: 'autre/Depot' }, 'autre/Depot', 'essais'],
    [{ repository: 'prive/Copie' }, { SCMIXER_GITHUB_REPO: '  ' }, 'prive/Copie', 'main'],
  ];
  for (const [stored, env, repository, ref] of cases) {
    fs.rmSync(file, { force: true });
    const text = stored && JSON.stringify(stored);
    if (text) fs.writeFileSync(file, text);
    // Deux démarrages : lire ne réécrit rien, pas même l'ancienne valeur par défaut.
    for (let start = 0; start < 2; start++) {
      const now = new GithubSettings(folder, env).describe();
      assert.deepEqual([now.repository, now.ref], [repository, ref], text);
      assert.equal(now.releases, `https://github.com/${repository}/releases`);
      assert.equal(now.official, /^timox\//.test(repository));
    }
    assert.equal(fs.existsSync(file) ? fs.readFileSync(file, 'utf8') : undefined, text);
  }
  const saved = () => JSON.parse(fs.readFileSync(file, 'utf8'));
  fs.rmSync(file, { force: true });
  // Le jeton seul ne fige ni le défaut affiché, ni ce que l'environnement impose.
  new GithubSettings(folder, { SCMIXER_GITHUB_REPO: 'autre/Depot', SCMIXER_GITHUB_REF: 'x' }).update({
    token: 'jeton',
  });
  assert.deepEqual(saved(), { token: 'jeton' });
  // Revenir au défaut : le dépôt seul est effacé, le jeton et la branche restent.
  fs.writeFileSync(file, JSON.stringify({ token: 'jeton', repository: 'timox/SCMixer', ref: 'essais' }));
  const settings = new GithubSettings(folder, {});
  assert.equal(settings.update({ repository: '' }).repository, official);
  assert.deepEqual(saved(), { token: 'jeton', ref: 'essais' });
  // Des réglages illisibles ne renvoient pas vers le dépôt par défaut.
  fs.writeFileSync(file, '{');
  assert.throws(() => settings.current(), /Réglages GitHub invalides/);
});

test('Maquette enregistrée avec l’ancien catalogue : familles et constantes lues avec les clés du graphe', () => {
  const model = portableModel({ content: storedSession(fourStereoSession(emptySession())) });
  const { bricks } = model;
  const id = (pattern) => bricks.find((f) => pattern.test(f.name)).id;
  const eq = id(/ - DJ EQ 4$/);
  const vcf = id(/ - DJ VCF$/);
  const key = (family, name) => bricks.find((f) => f.id === family).params.find((p) => p.name === name).key;
  const migrated = migrateLayout(
    {
      interface: {
        tabs: ['Filtres'],
        dsp: {
          eq: { tab: 1, knob: 'arc', order: ['eq.bass', 'eq.air', 'eq.enabled'] },
          vcf: { tab: 1 },
          multiband: { tab: 1 },
          input: { knob: 'drag' },
        },
        large: ['eq.bass', 'mix.level', 'multiband.low.gain'],
        constants: ['eq.air', 'eq.enabled', 'vcf.resonance', 'mix.level', 'output.eq', 'multiband.low.bypass'],
      },
      columnOrder: [0, 1, 2, 3],
    },
    bricks,
  );
  assert.deepEqual(migrated.interface.dsp, {
    [eq]: { tab: 1, knob: 'arc', order: [key(eq, 'bassDb'), key(eq, 'airDb')] },
    [vcf]: { tab: 1 },
    input: { knob: 'drag' },
  });
  assert.deepEqual(migrated.interface.constants, [
    key(eq, 'airDb'),
    eq + '.active',
    key(vcf, 'filterQ'),
    'mix.volume',
    'output.eq.eqBypass',
  ]);
  assert.deepEqual(migrated.interface.large, [key(eq, 'bassDb')]);
  assert.deepEqual(migrated.columnOrder, [0, 1, 2, 3]);
  assert.doesNotThrow(() => validatePortableLayout(model.graph, bricks, { layout: migrated, icon: '' }));
});

test('Contrôleurs du socle : moteurs MIDI et OSC, carte par étape, réglages disparus retirés', () => {
  const model = portableModel({ content: storedSession(fourStereoSession(emptySession())) });
  const { bricks, graph } = model;
  const [lane] = graph.lanes;
  const mix = lane.ops.find((op) => op.family === 'mix').id;
  const cc = { type: 'cc', channel: 2, number: 20, mode: 'relative' };
  const control = {
    engines: ['midi', 'osc'],
    device: true,
    port: 9000,
    reply: { host: '192.168.1.20', port: 9001 },
    map: {
      [`${mix}:volume`]: { midi: cc, osc: '/table/1/niveau' },
      [`${lane.id}:lane-cue:mute`]: { midi: null, osc: '' },
    },
  };
  const read = (value) => LayoutSave.shape.layout.safeParse({ interface: { control: value } });
  const check = (value) =>
    validatePortableLayout(graph, bricks, { layout: { interface: { control: value } }, icon: '' });
  assert.ok(read(control).success);
  assert.doesNotThrow(() => check(control));
  const map = (link) => ({ map: { [`${mix}:volume`]: link } });
  for (const bad of [
    { engines: ['midi', 'midi'] },
    { engines: ['dmx'] },
    { device: 'oui' },
    { port: 80 },
    { reply: { host: 'a b', port: 1 } },
    map({ midi: { ...cc, channel: 17 } }),
    map({ midi: { ...cc, type: 'note' } }),
    map({ midi: { ...cc, type: 'bend', mode: 'absolute' } }),
    map({ osc: 'volume' }),
    map({ osc: '/mx/quit' }),
    map({ osc: '/é' }),
  ])
    assert.ok(!read(bad).success, JSON.stringify(bad));
  assert.throws(() => check({ engines: ['osc'], device: true }), /demande le moteur MIDI/);
  assert.throws(() => check({ map: { 'parti:volume': { osc: '/a' } } }), /absent du modèle/);
  const layout = { interface: { control: { ...control, map: { ...control.map, 'parti:volume': { osc: '/a' } } } } };
  assert.deepEqual(migrateLayout(layout, bricks, graph).interface.control, control);
});

test('Source fichier : exportée sans entrée physique ni chemin', () => {
  const session = fourStereoSession(emptySession());
  const source = session.sources[0];
  delete source.inputs;
  source.file = { path: '/musique/privé.wav', playing: true, loop: false };
  const insertLane = session.lanes.find((l) => l.sourceId === session.sources[1].id);
  const insert = addLaneStep(
    session,
    insertLane,
    {
      type: 'processing',
      stage: 'laneFile',
      after: insertLane.steps.find((s) => s.stage === 'input').id,
    },
    24000,
  );

  const { graph } = portableModel({ content: storedSession(session) });
  const lane = graph.lanes.find((l) => l.sourceId === source.id);
  assert.deepEqual(lane.inputs, []);
  assert.deepEqual(lane.file, { loop: false });
  assert.ok(!JSON.stringify(graph).includes('privé'));
  assert.ok(graph.lanes.every((l) => l === lane || !('file' in l)));
  const fileInsert = graph.lanes.find((l) => l.id === insertLane.id).ops.find((op) => op.id === insert.id);
  assert.equal(fileInsert.family, 'laneFile');
  assert.deepEqual(fileInsert.sheet, { scope: 'synthdef', stage: 'mx_laneFile_{width}' });
  assert.equal(fileInsert.inserted, true);
  assert.deepEqual(
    fileInsert.controls.map((c) => c.control),
    ['replace', 'level'],
  );
  assert.equal(fileInsert.controls.find((c) => c.control === 'level').display, 'db');
  assert.equal(fileInsert.args.loop, 1);
  const fileSource = { kind: 'file-player', laneId: lane.id, opId: source.id + '#file' };
  const fileStep = { kind: 'file-player', laneId: insertLane.id, opId: fileInsert.id };
  const layout = {
    interface: {
      presentationMode: 'explicit',
      pages: { 0: { columns: 2, cells: { '#1': 0, '#2': 1 }, elements: { '#1': fileSource, '#2': fileStep } } },
    },
  };
  const validate = () => validatePortableLayout(graph, [], { layout, icon: '' }, []);
  validate();
  const page = layout.interface.pages[0];
  page.elements['#2'] = fileSource;
  assert.throws(validate, /Lecteur fichier non disponible ou répété/);
  delete page.elements['#2'];
  delete page.cells['#2'];
  assert.throws(validate, /Lecteur fichier sans placement explicite/);
});

test('SynthDefs jouées : écrites avec leurs bus, à côté de celles à traduire', () => {
  const { graph } = portableModel({ content: storedSession(fourStereoSession(emptySession())) });
  assert.ok(!portableSynthDefScript(graph.defs, 'a').includes('mxPlayed'));
  const script = portableSynthDefScript(graph.defs, 'a', 'C:\\b', [1, 2, 2]);
  assert.match(script, /"C:\/b" \+\/\+ name/);
  assert.match(script, /mxPlayed: true/);
  assert.match(script, /mx_laneSpectrum_2/);
  assert.match(script, /~mxSourceFactoriesFor\.\(2, \["inputGain","mix"\]\)/);
  assert.doesNotMatch(script, /~mxBuildSourceDefs\./);
  assert.match(script, /~mxOutputFactoriesFor\.\(false, \[\\mx_output_eq, \\mx_output_mix\]\)/);
  assert.doesNotMatch(script, /~mxBuildOutputDefs\./);
  assert.equal(script.match(/~mxLaneFactories\.\([12]\)/g).length, 2);
  assert.doesNotMatch(script, /~mxLaneDefs\./);
  assert.match(script, /played\.\("mx_laneTap_2", natives\[\\mx_laneTap_2\]\)/);
});

test('Valeurs figées : états, Cue, sourdines et niveaux des branches écrits dans une copie du graphe', () => {
  const gain = (control) => ({ op: 1, control });
  const graph = {
    lanes: [
      {
        id: 'a',
        kind: 'source',
        mute: true,
        ops: [
          {
            family: 'comp',
            inserted: true,
            bypass: false,
            args: { ratio: 2 },
            controls: [{ control: 'ratio', min: 1, max: 20 }],
          },
          { kind: 'laneSum', args: { leftGain: 1, rightGain: 1 } },
          { family: 'mix', args: { mute: 0 }, controls: [{ control: 'mute', type: 'boolean' }] },
        ],
        bands: [{ gain: gain('leftGain') }, { gain: gain('rightGain') }],
        destinations: [
          { lane: 'cue', mute: true },
          { lane: 'master', mute: false },
        ],
      },
      {
        id: 'cue',
        kind: 'output',
        outputId: 'cue',
        ops: [{ family: 'output.mix', args: {}, controls: [] }],
        destinations: [],
      },
    ],
  };
  const before = structuredClone(graph);
  const [source, cue] = graphWithValues(graph, {
    'comp.active': 0,
    'mix.cue': 1,
    'mix.mute': 0,
    'output.mix.mute': 1,
    'band.level': 0.5,
  }).lanes;
  assert.equal(source.ops[0].bypass, true);
  assert.deepEqual(
    source.destinations.map((d) => d.mute),
    [false, false],
  );
  assert.deepEqual([source.mute, source.ops[2].args.mute], [undefined, 0]);
  assert.deepEqual(source.ops[1].args, { leftGain: 0.5, rightGain: 0.5 });
  assert.equal(cue.mute, true);
  assert.deepEqual(graph, before);
  assert.equal(graphWithValues(graph, {}), graph);
});

test('Valeurs figées : les règles entre réglages valent aussi avec ceux du modèle', () => {
  const conflict = (args) => graphConflict({ lanes: [{ ops: [{ args }, {}] }] });
  assert.equal(conflict({ minHz: 20, maxHz: 20000, eqLowMidFreq: 250, eqMidHighFreq: 4000, eqBand1Notch: 1 }), null);
  assert.match(conflict({ minHz: 500, maxHz: 500 }), /minHz doit rester inférieur à maxHz/);
  assert.match(conflict({ clipperLo: 0.5, clipperHi: -0.5 }), /clipperLo doit rester inférieur à clipperHi/);
  assert.match(conflict({ lowMidFreq: 5000, midHighFreq: 4000 }), /lowMidFreq/);
  assert.match(conflict({ eqBand2Notch: 1, eqBand2LowShelf: 1 }), /eqBand2 a deux formes/);
  assert.equal(conflict({ eqBand1Notch: 1, eqBand2BandPass: 1 }), null);
});

test('Maquette enregistrée avec la forme « − et + » : lue comme « À glisser »', () => {
  const saved = {
    interface: { knob: 'stepper', fader: 'led', dsp: { mix: { knob: 'stepper' }, input: { knob: 'arc' } } },
  };
  assert.deepEqual(currentLayout(saved), {
    interface: { knob: 'drag', fader: 'led', dsp: { mix: { knob: 'drag' }, input: { knob: 'arc' } } },
  });
  assert.equal(saved.interface.knob, 'stepper');
  assert.deepEqual(currentLayout({ columnOrder: [0], console: true }), { columnOrder: [0] });
});

test('Portable : deux sources sur les mêmes canaux physiques sont signalées à la revue', () => {
  const content = storedSession(fourStereoSession(emptySession()));
  const [first, second] = content.sources;
  const shared = {
    ...content,
    sources: [first, { ...structuredClone(first), id: second.id }, ...content.sources.slice(2)],
  };
  assert.throws(() => portableModel({ content: shared }), /déjà prises par/);
});

test('Portable : deux destinations sur les mêmes sorties physiques sont signalées à la revue', () => {
  const content = storedSession(fourStereoSession(emptySession()));
  const physical = (id) => content.lanes.find((l) => l.outputId === id).destinations.find((d) => d.kind !== 'lane');
  const shared = structuredClone(content);
  const cue = shared.lanes.find((l) => l.outputId === 'cue').destinations.find((d) => d.kind !== 'lane');
  cue.firstChannel = physical('master').firstChannel;
  assert.throws(() => portableModel({ content: shared }), /sorties .* déjà prises par/);
  assert.doesNotThrow(() => portableModel({ content }));
});

test('Portable : la variante d’un étage fixe garde le réglage actif / contourné de son enveloppe', async () => {
  const { describe } = await import('../src/session/portable-graph.js');
  const variant = { controls: [{ name: 'ceiling', min: 0, max: 1 }] };
  const family = { id: 'variant.x', fields: [] };
  const fixed = describe({ kind: 'limiter', args: { mxVar0: 0.5, limiterEnabled: 0, mxFirst: 0 } }, family, variant);
  assert.deepEqual(
    fixed.map((c) => [c.control, c.label, c.type]),
    [
      ['mxVar0', 'ceiling', 'number'],
      ['limiterEnabled', 'Actif', 'boolean'],
    ],
  );
  const bypass = describe({ kind: 'compressor', args: { mxVar0: 0.5, compressorBypass: 1 } }, family, variant);
  assert.equal(bypass.at(-1).label, 'Contourné');
  // Étape insérée : l'exécuteur porte son état (réglage « active » de la famille).
  const inserted = describe(
    { kind: 'limiter', inserted: true, args: { mxVar0: 0.5, limiterEnabled: 1 } },
    family,
    variant,
  );
  assert.deepEqual(
    inserted.map((c) => c.control),
    ['mxVar0'],
  );
});

test('Compilation portable : nom public accepté par le workflow', async () => {
  const { workflowName } = await import('../src/session/portable-build.js');
  assert.equal(workflowName('Mes « platines » 4 · été'), 'Mes - platines - 4 - ete');
  assert.equal(workflowName('EQDJ'), 'EQDJ');
  assert.equal(workflowName('🎧'), '');
});

test('Portable : un étage fixe de sortie contourné n’arrive ni dans le graphe ni dans la maquette', () => {
  const content = storedSession(fourStereoSession(emptySession()));
  const kinds = (c) =>
    portableModel({ content: c })
      .graph.lanes.find((l) => l.outputId === 'master')
      .ops.map((op) => op.kind);
  assert.deepEqual(kinds(content), ['outputEq', 'outputMix']);
  const enabled = structuredClone(content);
  const master = enabled.lanes.find((l) => l.outputId === 'master');
  for (const stage of ['infraHpf', 'clipper']) master.steps.find((s) => s.stage === stage).settings.enabled = true;
  master.steps.find((s) => s.stage === 'eq').settings.bypass = true;
  assert.deepEqual(kinds(enabled), ['outputInfraHpf', 'outputMix', 'outputClipper']);
  assert.ok(portableModel({ content: enabled }).bricks.some((f) => f.id === 'output.clipper'));
});

test('Onglets par couloir : noms coupés sans espace final, uniques, et une seule page au-delà de 24', () => {
  const graph = (names) => ({ lanes: names.map((name) => ({ kind: 'source', name, ops: [] })) });
  const long = 'A'.repeat(23);
  const { tabs } = laneLayout(graph([long + ' gauche', long + ' droite', '  ']), []).interface;
  assert.deepEqual(tabs, [long, 'A'.repeat(22) + ' 2', 'Couloir', 'Sortie']);
  const headphones = '\u{1F3A7}';
  const cut = laneLayout(graph([headphones + long, headphones + long]), []).interface.tabs;
  assert.deepEqual(cut.slice(0, 2), [headphones + 'A'.repeat(22), headphones + 'A'.repeat(20) + ' 2']);
  assert.ok(cut.every((tab) => tab.length <= 24));
  assert.deepEqual(laneLayout(graph(Array.from({ length: 23 }, (_, i) => 'Voie ' + i)), []), {});
});

test('Une sonde de niveau ne remplace jamais un spectrographe au même point portable', () => {
  const graph = {
    lanes: [
      {
        id: 'src',
        kind: 'source',
        name: 'Entrée',
        width: 2,
        ops: [
          { kind: 'input', id: 'in', bus: 0 },
          { kind: 'mix', family: 'mix', id: 'mix', bus: 0 },
        ],
      },
    ],
  };
  const omitted = [];
  const ui = laneLayout(
    graph,
    [],
    [
      { point: 'src@in', mode: 'meter' },
      { point: 'src@entry', mode: 'history' },
      { point: 'src@mix', mode: 'meter' },
    ],
    omitted,
  ).interface;
  assert.deepEqual(omitted, ['src@in']);
  assert.deepEqual(ui.probeModes.s0, { 'op:in': 'spectrogram', end: 'meter' });
});

test('VST3 : modèle à bus hôte, maquette et export communs, sans session ni fabrication physique', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const sheets = Object.values((await h.call('GET', '/api/parameters')).body.source.lp.scDsp);
  const effects = ['scmixer.mixwarmchannel', 'scmixer.volume'].map(
    (id) => sheets.find((sheet) => sheet.id === id && sheet.vst3 === true).variantId,
  );
  const request = { name: 'Warm Channel', template: 'vst3', width: 2, effects };
  const stateBefore = snapshot((await h.call('GET', '/api/state')).body);
  const refused = await h.call('POST', '/api/presets', { ...request, effects: ['laneFile'] });
  assert.equal(refused.status, 400);
  assert.match(refused.body.error.message, /DSP non admis pour VST3.*laneFile/);
  const created = await h.call('POST', '/api/presets', request);
  assert.equal(created.status, 201);
  assert.equal(created.body.deliveryTarget, 'vst3');
  assert.equal(created.body.withOutputs, undefined);
  const { id } = created.body;
  assert.deepEqual(
    (await h.call('GET', '/api/models')).body.map((p) => p.deliveryTarget),
    ['vst3'],
  );
  const url = '/api/models/' + id;
  const { body: model, status } = await h.call('GET', url);
  assert.equal(status, 200);
  assert.equal(model.deliveryTarget, 'vst3');
  assert.equal(model.graph.sources, undefined);
  assert.equal(model.graph.outputDestinations, undefined);
  const [lane] = model.portable.lanes;
  assert.deepEqual(model.portable.host, {
    input: { lane: lane.id, width: 2 },
    output: { lane: lane.id, width: 2 },
  });
  assert.equal(lane.inputs, undefined);
  assert.deepEqual(lane.destinations, []);
  assert.deepEqual(
    lane.ops.map((op) => op.id),
    model.graph.lanes[0].steps.map((step) => step.id),
  );
  assert.deepEqual(
    model.graph.lanes[0].steps.map((step) => step.variantId),
    effects,
  );
  assert.deepEqual(
    model.portable.defs.map((d) => d.variant.def),
    model.graph.lanes[0].steps.map((step) => step.variant.def),
  );
  assert.ok(model.bricks.some((family) => family.params.some((p) => p.name === 'hpHz')));
  const draft = { revision: model.revision, layoutRevision: '', layout: model.proposal, icon: '' };
  assert.equal(
    (await h.call('PUT', url + '/layout', { ...draft, layout: { interface: { control: { engines: ['midi'] } } } }))
      .status,
    400,
  );
  const saved = await h.call('PUT', url + '/layout', draft);
  assert.equal(saved.status, 200);
  const revisions = { revision: saved.body.revision, layoutRevision: saved.body.layoutRevision };
  for (const vst3Name of ['Écho', 'con', 'Dossier/', 'Nom '])
    assert.equal((await h.call('POST', url + '/export', { ...revisions, vst3Name })).status, 400);
  const delivery = { ...revisions, vst3Name: 'Warm_Channel' };
  const exported = await h.call('POST', url + '/export', delivery);
  assert.equal(exported.status, 200);
  assert.equal(exported.body.deliveryTarget, 'vst3');
  assert.deepEqual(exported.body.hostContent, model.graph);
  const target = { repository: 'timox/Essai', ref: 'essais' };
  await h.call('PUT', '/api/github', { ...target, token: 'jeton_enregistre' });
  const realFetch = globalThis.fetch;
  let sent;
  t.after(() => {
    globalThis.fetch = realFetch;
  });
  globalThis.fetch = (path, options) => {
    if (!String(path).startsWith('https://api.github.com/')) return realFetch(path, options);
    sent = JSON.parse(options.body);
    assert.equal(String(path), 'https://api.github.com/repos/timox/Essai/actions/workflows/vst3.yml/dispatches');
    return Promise.resolve(new Response(null, { status: 204 }));
  };
  assert.equal((await h.call('POST', url + '/build', { ...revisions, target, verifyAudio: true })).status, 400);
  assert.equal(
    (await h.call('POST', url + '/build', { ...revisions, target: { ...target, ref: 'main' } })).status,
    409,
  );
  assert.equal(sent, undefined);
  const launched = await h.call('POST', url + '/build', { ...delivery, target });
  assert.equal(launched.status, 202, JSON.stringify(launched.body));
  assert.equal(launched.body.runs, 'https://github.com/timox/Essai/actions/workflows/vst3.yml');
  assert.equal(sent.ref, 'essais');
  assert.equal(sent.inputs.model_name, delivery.vst3Name);
  assert.deepEqual(JSON.parse(gunzipSync(Buffer.from(sent.inputs.model.slice(13), 'base64'))), exported.body);
  assert.deepEqual(exported.body.graph, model.portable);
  assert.equal((await h.call('POST', url + '/build', revisions)).status, 400);
  assert.equal((await h.call('POST', '/api/presets/' + id + '/apply')).status, 400);
  assert.deepEqual(snapshot((await h.call('GET', '/api/state')).body), stateBefore);
});

test('VST3 : le compresseur natif déclare un seul bus auxiliaire, sans entrée physique', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const effect = (await h.call('GET', '/api/parameters')).body.source.inputCompressor.vst3Effect;
  const { status, body } = await h.call('POST', '/api/presets', {
    name: 'Sidechain',
    template: 'vst3',
    width: 2,
    effects: [effect.variantId, effect.variantId],
  });
  assert.equal(status, 201);
  const model = (await h.call('GET', '/api/models/' + body.id)).body;
  const { host, lanes, defs } = model.portable;
  const lane = lanes[0];
  assert.deepEqual(host.sidechain, { lane: lane.id, width: effect.sidechainWidth });
  assert.equal(lane.inputs, undefined);
  assert.deepEqual(
    lane.ops.map((op) => op.def),
    [0, 0],
  );
  assert.equal(defs[0].name, 'mx_inputCompressor_2');
  assert.equal(defs.length, 1);
});

test('VST3 : égaliseur stéréo de la bibliothèque, deux instances du même éditeur de courbe', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const effect = (await h.call('GET', '/api/parameters')).body.output.eq.vst3Effect;
  const request = {
    name: 'Égalisation',
    template: 'vst3',
    width: effect.width,
    effects: [effect.variantId, effect.variantId],
  };
  const mono = await h.call('POST', '/api/presets', { ...request, width: 1 });
  assert.equal(mono.status, 400);
  assert.match(mono.body.error.message, /nécessite un bus stéréo/);
  const created = await h.call('POST', '/api/presets', request);
  assert.equal(created.status, 201);
  const model = await h.call('GET', '/api/models/' + created.body.id);
  assert.equal(model.status, 200);
  const {
    defs,
    lanes: [lane],
  } = model.body.portable;
  assert.equal(defs.length, 1);
  assert.equal(defs[0].name, 'mx_output_eq');
  assert.equal(new Set(lane.ops.map((op) => op.id)).size, 2);
  for (const op of lane.ops) {
    assert.equal(op.family, 'output.eq');
    assert.equal(op.def, 0);
    assert.ok(op.controls.some(({ control }) => control === 'eqBand1HighPass'));
    assert.equal(op.inserted, undefined);
  }
});

test('VST3 : compression parallèle et contrôles de branches dans la maquette', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const sheets = Object.values((await h.call('GET', '/api/parameters')).body.source.lp.scDsp);
  const compressor = sheets.find((sheet) => sheet.id === 'scmixer.compress' && sheet.vst3);
  const request = {
    name: 'Compression parallèle',
    template: 'vst3',
    width: 2,
    effects: [{ id: compressor.variantId, parallel: true }],
  };
  const created = await h.call('POST', '/api/presets', request);
  assert.equal(created.status, 201);
  const url = '/api/models/' + created.body.id;
  const { body: model, status } = await h.call('GET', url);
  assert.equal(status, 200);
  const { host, lanes, defs } = model.portable;
  const [lane] = lanes;
  assert.equal(lanes.length, 1);
  assert.deepEqual(host, { input: { lane: lane.id, width: 2 }, output: { lane: lane.id, width: 2 } });
  assert.equal(defs.length, 1);
  const [dry, wet] = lane.bands;
  assert.equal(lane.bands.length, 2);
  assert.notEqual(dry.bus, wet.bus);
  const sum = lane.ops[dry.gain.op];
  assert.equal(sum.kind, 'laneSum');
  assert.deepEqual(
    [dry.gain, wet.gain],
    [
      { op: dry.gain.op, control: 'leftGain' },
      { op: dry.gain.op, control: 'rightGain' },
    ],
  );
  assert.deepEqual(
    lane.ops.filter((op) => op.def !== undefined).map((op) => op.bus),
    [wet.bus],
  );
  assert.deepEqual(
    lane.ops.filter((op) => op.kind === 'laneMeter').map((op) => op.bus),
    [dry.bus, wet.bus],
  );
  assert.ok(model.bricks.some((family) => family.params.some((p) => p.key === 'band.level')));
  const { body: spec } = await h.call('GET', '/api/openapi.json');
  const linkedSpec = spec.components.schemas.PortableElements.additionalProperties.oneOf.find(
    (element) => element.properties.kind?.const === 'control',
  );
  assert.deepEqual(linkedSpec.properties.render.enum, ['knob', 'fader', 'switch']);
  const layout = structuredClone(model.proposal);
  const pages = (layout.interface.pages ??= {});
  const linked = { kind: 'control', lane: 's0', op: dry.id, control: 'band.level', render: 'fader', shape: 'marker' };
  const effect = lane.ops.find((op) => op.def !== undefined);
  const active = {
    kind: 'control',
    lane: 's0',
    op: effect.id,
    control: effect.family + '.active',
    render: 'switch',
    shape: 'power',
  };
  assert.ok(effect.inserted);
  const page = layout.interface.blocks?.s0?.tab ?? 0;
  pages['0'] = { ...pages['0'], columns: 8, elements: { '#1': linked, '#2': { ...linked, op: wet.id }, '#3': active } };
  pages[page] = { ...pages[page], selector: ['s0.b0', 's0.b1'] };
  const save = (layout) =>
    h.call('PUT', url + '/layout', {
      revision: model.revision,
      layoutRevision: '',
      layout,
      icon: '',
    });
  for (const op of ['missing-branch', sum.id]) {
    const invalid = structuredClone(layout);
    invalid.interface.pages['0'].elements['#2'].op = op;
    assert.equal((await save(invalid)).status, 400);
  }
  const incorrectSwitch = structuredClone(layout);
  incorrectSwitch.interface.pages['0'].elements['#3'] = { ...active, control: 'band.level', op: dry.id };
  assert.equal((await save(incorrectSwitch)).status, 400);
  const duplicate = structuredClone(layout);
  duplicate.interface.pages[page].selector = ['s0.b0', 's0.b0'];
  assert.equal((await save(duplicate)).status, 400);
  const saved = await save(layout);
  assert.equal(saved.status, 200, JSON.stringify(saved.body));
  assert.equal(model.vst3Name, 'Compression parallele');
  const exported = await h.call('POST', url + '/export', {
    vst3Name: model.vst3Name,
    revision: saved.body.revision,
    layoutRevision: saved.body.layoutRevision,
  });
  assert.equal(exported.status, 200);
  assert.deepEqual(exported.body.graph, model.portable);
  assert.deepEqual(exported.body.layout, layout);
  assert.deepEqual((await h.call('GET', url)).body.maquette.layout, layout);
});

test('VST3 : deux profils Faust natifs partagent la définition, pas les réglages', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const sheets = Object.values((await h.call('GET', '/api/parameters')).body.source.lp.scDsp);
  const low = sheets.find((sheet) => sheet.id === 'faust.lowend');
  assert.equal(low.engine, 'faust');
  assert.equal(low.parameters.length, 8);
  for (const [name, min, max] of [
    ['punch', -36, 36],
    ['sustain', -36, 36],
    ['threshold', -72, 0],
    ['ratio', 1, 100],
  ]) {
    const parameter = low.parameters.find((p) => p.name === name);
    assert.deepEqual([parameter.min, parameter.max], [min, max]);
  }
  const volume = sheets.find((sheet) => sheet.id === 'scmixer.volume').variantId;
  const effects = [{ id: low.id, profile: 'Tight Kick' }, volume, { id: low.id, profile: 'Deep Bass' }];
  const request = { name: 'Low end', template: 'vst3', width: 2, effects };
  assert.equal((await h.call('POST', '/api/presets', { ...request, width: 1 })).status, 400);
  assert.equal(
    (await h.call('POST', '/api/presets', { ...request, effects: [{ id: low.id, profile: 'unknown' }] })).status,
    400,
  );
  const created = await h.call('POST', '/api/presets', request);
  assert.equal(created.status, 201, JSON.stringify(created.body));
  const url = '/api/models/' + created.body.id;
  const result = await h.call('GET', url);
  assert.equal(result.status, 200, JSON.stringify(result.body));
  const model = result.body;
  const ops = model.portable.lanes[0].ops;
  assert.equal(ops.length, 3);
  assert.equal(ops[0].def, ops[2].def);
  assert.notDeepEqual(ops[0].args, ops[2].args);
  assert.equal(ops[0].controls.length, 8);
  const punch = ops[0].controls.find((c) => c.control === 'punch');
  assert.deepEqual([punch.min, punch.max], [-36, 36]);
  assert.equal(model.portable.defs[ops[0].def].faust.id, low.id);
  assert.match(model.portable.defs[ops[0].def].faust.sourceSha256, /^[0-9a-f]{64}$/);
  const saved = await h.call('PUT', url + '/layout', {
    revision: model.revision,
    layoutRevision: '',
    layout: model.proposal,
    icon: '',
  });
  assert.equal(saved.status, 200, JSON.stringify(saved.body));
  const exported = await h.call('POST', url + '/export', {
    revision: saved.body.revision,
    layoutRevision: saved.body.layoutRevision,
  });
  assert.equal(exported.status, 200);
  assert.deepEqual(exported.body.graph, model.portable);
});

test('VST3 : LowEnd Boost Extended expose les réglages natifs et refuse un bus mono', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const sheets = Object.values((await h.call('GET', '/api/parameters')).body.source.lp.scDsp);
  const boost = sheets.find((sheet) => sheet.id === 'faust.lowendboostextended');
  assert.equal(boost.engine, 'faust');
  assert.deepEqual(
    boost.parameters.map(({ name, min, max, default: initial }) => [name, min, max, initial]),
    [
      ['Boost', 0, 36, 6],
      ['Focus', 0.5, 4, 1.4],
      ['Frequency', 20, 500, 80],
    ],
  );
  const request = { name: 'LowEnd Boost Extended', template: 'vst3', width: 2, effects: [boost.id] };
  assert.equal((await h.call('POST', '/api/presets', { ...request, width: 1 })).status, 400);
  const created = await h.call('POST', '/api/presets', request);
  assert.equal(created.status, 201, JSON.stringify(created.body));
  const result = await h.call('GET', '/api/models/' + created.body.id);
  assert.equal(result.status, 200);
  const graph = result.body.portable;
  const [op] = graph.lanes[0].ops;
  assert.equal(graph.defs[op.def].faust.id, boost.id);
  assert.deepEqual(op.args, { Boost: 6, Focus: 1.4, Frequency: 80 });
});

test('Direct natif : les clés du catalogue restent les mêmes dans les contrôles de maquette', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const family = 'scvst.direct.filtre-et-niveau';
  const effects = [{ id: family, modulation: [{ source: 'lfo', parameter: 'gain', rateHz: 17, depth: 0.08 }] }];
  const created = await h.call('POST', '/api/presets', { name: 'Direct', template: 'vst3', width: 2, effects });
  assert.equal(created.status, 201, JSON.stringify(created.body));
  const url = '/api/models/' + created.body.id;
  const { status, body: model } = await h.call('GET', url);
  assert.equal(status, 200);
  const op = model.portable.lanes[0].ops[0];
  const key = family + '.modDepth_gain';
  assert.equal(op.family, family);
  assert.ok(op.controls.some((c) => c.control === 'modDepth_gain'));
  const layout = structuredClone(model.proposal);
  const linked = { kind: 'control', lane: 's0', op: op.id, control: key, render: 'knob' };
  layout.interface.pages ??= {};
  layout.interface.pages['0'] = { columns: 8, elements: { '#1': linked } };
  layout.interface.dsp = { ...layout.interface.dsp, [family]: { order: [key] } };
  layout.interface.labels = { ...layout.interface.labels, [key]: 'Profondeur gain' };
  const save = (layout) =>
    h.call('PUT', url + '/layout', { revision: model.revision, layoutRevision: '', layout, icon: '' });
  const invalid = structuredClone(layout);
  invalid.interface.pages['0'].elements['#1'].control = family + '.modDepth_absent';
  const rejected = await save(invalid);
  assert.equal(rejected.status, 400);
  assert.match(rejected.body.error.message, /modDepth_absent/);
  const saved = await save(layout);
  assert.equal(saved.status, 200, JSON.stringify(saved.body));
  const { body: spec } = await h.call('GET', '/api/openapi.json');
  const controlSpec = spec.components.schemas.PortableElements.additionalProperties.oneOf.find(
    (element) => element.properties.kind?.const === 'control',
  );
  assert.match(key, new RegExp(controlSpec.properties.control.pattern));
  const exported = await h.call('POST', url + '/export', {
    revision: saved.body.revision,
    layoutRevision: saved.body.layoutRevision,
  });
  assert.equal(exported.status, 200, JSON.stringify(exported.body));
  assert.equal(exported.body.layout.interface.pages['0'].elements['#1'].control, key);
  assert.deepEqual(exported.body.graph, model.portable);
});

test('Faust natif : les fiches exposent les plafonds et compensations des sources SC-VST', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const sheets = (await h.call('GET', '/api/parameters')).body.source.lp.scDsp;
  const help = (id, name) => sheets[id].parameters.find((p) => p.name === name).help;
  for (const id of ['01', '03', '04', '05', '11', '13', '14', '17', '18']) {
    const key = 'scvst.acid' + id;
    assert.match(sheets[key].summary, /tanh.*0,8.*Volume seul/);
    assert.match(help(key, 'niveau'), /0,8.*−1,94 dBFS/);
    assert.match(help(key, 'bpm'), /40.*300/);
    assert.match(help(key, 'sync'), /0,5.*positif/);
  }
  assert.match(help('scvst.acid01', 'octaves'), /60.*12 000 Hz/);
  assert.match(help('scvst.acid11', 'balayage'), /11 000 Hz/);
  assert.match(help('scvst.acid17', 'horloge'), /19 000 Hz/);
  assert.match(help('scvst.direct.saturation-compensee', 'drive'), /0,353553/);
  assert.match(help('scvst.direct.chaine-dub', 'drive'), /racine carrée/);
  assert.match(help('scvst.direct.clip-apres-calcul', 'commande'), /1\/3.*4\/3.*1\/4/);
  assert.match(help('scvst.direct.filtre-et-niveau', 'gain'), /aucune amplification/);
  assert.match(help('scvst.direct.echo-court', 'melange'), /40 %/);
  assert.match(help('scvst.direct.chaine-voix', 'seuilDb'), /2,86/);
  assert.match(help('scvst.direct.compression-anticipee', 'attaqueMs'), /retard.*lookahead/);
  assert.match(sheets['scvst.direct.compression-par-ratio'].summary, /10 ms.*150 ms/);
  assert.match(help('scvst.direct.coupe-bande', 'largeur'), /relative.*Q/);
  assert.match(sheets['scvst.direct.derive-continue'].summary, /tanh.*LeakDC/);
  assert.match(help('scvst.direct.filtre-suiveur', 'excursionHz'), /8 500 Hz/);
  assert.match(sheets['scvst.direct.limiteur-de-cretes'].summary, /10 ms.*20 ms de latence/);
  assert.match(help('scvst.direct.modulation-en-anneau', 'melange'), /−1 à 1/);
  assert.match(sheets['scvst.direct.panoramique-mobile'].summary, /mono.*opposition de phase/);
  assert.match(sheets['scvst.direct.peigne-resonnant'].summary, /0,7.*0,2/);
  assert.match(help('scvst.direct.quantification', 'niveaux'), /1\/4.*1\/256/);
  assert.match(help('scvst.direct.reduction-cadence', 'cadenceHz'), /maintien.*pas la fréquence/);
  assert.match(sheets['scvst.direct.transposeur'].summary, /100 ms/);
  assert.match(help('scvst.direct.tremolo', 'profondeur'), /gain unitaire.*0 à 1/);
});

test('Faust natif : modulations LFO et enveloppe, bus auxiliaire unique, profondeur indépendante et transport exclu', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const m = (parameter, rateHz, depth) => ({ source: 'lfo', parameter, rateHz, depth });
  const e = (parameter, attackMs, releaseMs, depth) => ({ source: 'envelope', parameter, attackMs, releaseMs, depth });
  const a = { id: 'faust.lowend', modulation: [e('mix', 10, 100, 80), e('punch', 30, 200, -10), m('threshold', 2, 2)] };
  const b = { id: 'faust.lowend', modulation: [m('threshold', 2, 0), e('punch', 30, 200, 2), e('mix', 10, 100, 0)] };
  const acid = { id: 'scvst.acid17', modulation: [e('niveau', 10, 100, 0.2)] };
  const request = { name: 'Modulation', template: 'vst3', width: 2, effects: [a, b, acid] };
  const { body: spec } = await h.call('GET', '/api/openapi.json');
  const selection = spec.components.schemas.PresetCreate.properties.effects.items.oneOf.find(
    (item) => item.type === 'object',
  );
  assert.deepEqual(
    selection.properties.modulation.items.oneOf.map((item) => item.required),
    [
      ['source', 'parameter', 'rateHz', 'depth'],
      ['source', 'parameter', 'attackMs', 'releaseMs', 'depth'],
    ],
  );
  const sheets = (await h.call('GET', '/api/parameters')).body.source.lp.scDsp;
  assert.deepEqual(
    sheets['faust.lowend'].lfoTargets.find((target) => target.parameter === 'mix'),
    {
      parameter: 'mix',
      depthControl: 'modDepth_mix',
      min: -100,
      max: 100,
      unit: '%',
    },
  );
  assert.ok(!sheets['scvst.acid17'].lfoTargets.some((target) => target.parameter === 'hostPhase'));
  const depth = sheets['faust.lowend'].functions.find(
    (fn) => fn.name === 'hslider' && fn.parameters[0].controls.includes('modDepth_mix'),
  );
  assert.ok(depth.parameters[0].impact.includes('/Low_End/modDepth_mix'));

  for (const invalid of [
    { ...a, modulation: [m('absent', 2, 1)] },
    { ...a, modulation: [m('mix', 2, 1), e('mix', 10, 100, 2)] },
    { ...a, modulation: [m('mix', 2, 101)] },
    { ...a, modulation: [m('mix', 0, 1)] },
    { ...a, modulation: [e('mix', 0, 100, 1)] },
    { ...a, modulation: [e('mix', 10, 1e-45, 1)] },
    { ...acid, modulation: [e('hostPhase', 10, 100, 0.1)] },
    { ...a, id: 'inputCompressor' },
  ])
    assert.equal((await h.call('POST', '/api/presets', { ...request, effects: [invalid] })).status, 400);
  const created = await h.call('POST', '/api/presets', request);
  assert.equal(created.status, 201, JSON.stringify(created.body));
  const url = '/api/models/' + created.body.id;
  const result = await h.call('GET', url);
  assert.equal(result.status, 200, JSON.stringify(result.body));
  const model = result.body,
    { defs, lanes } = model.portable;
  const [first, second, pixels] = lanes[0].ops;
  assert.equal(defs.length, 2);
  assert.equal(first.def, second.def);
  assert.deepEqual(model.portable.host.sidechain, { lane: 'host-main', width: 1 });
  assert.deepEqual(defs[first.def].faust.modulation, [
    { source: 'envelope', parameter: 'mix', attackMs: 10, releaseMs: 100 },
    { source: 'envelope', parameter: 'punch', attackMs: 30, releaseMs: 200 },
    { source: 'lfo', parameter: 'threshold', rateHz: 2 },
  ]);
  assert.equal(first.args.mix, second.args.mix);
  assert.equal(first.args.modDepth_mix, 80);
  assert.equal(second.args.modDepth_mix, 0);
  assert.equal(first.args.modDepth_punch, -10);
  assert.equal(pixels.args.modDepth_niveau, 0.2);
  assert.equal(first.controls.length, 11);
  assert.equal(pixels.controls.length, 9);
  assert.equal(first.controls.find((c) => c.control === 'modDepth_mix').min, -100);
  assert.ok(!pixels.controls.some((c) => c.control.startsWith('host')));
  const layout = structuredClone(model.proposal);
  const control = 'faust.lowend.modDepth_mix';
  const controlSpec = spec.components.schemas.PortableElements.additionalProperties.oneOf.find(
    (element) => element.properties.kind?.const === 'control',
  );
  assert.match(control, new RegExp(controlSpec.properties.control.pattern));
  const linked = { kind: 'control', lane: 's0', op: first.id, control, render: 'knob' };
  const page = {
    columns: 8,
    elements: {
      '#1': linked,
      '#2': { ...linked, op: second.id },
      '#3': { ...linked, control: 'faust.lowend.modDepth_threshold' },
    },
  };
  layout.interface.pages ??= {};
  layout.interface.pages['0'] = page;
  layout.interface.labels = { ...layout.interface.labels, [control]: 'Profondeur mix' };
  const save = (layout) =>
    h.call('PUT', url + '/layout', { revision: model.revision, layoutRevision: '', layout, icon: '' });
  for (const invalid of [
    { ...linked, control: 'faust.lowend.modDepth_absent' },
    { ...linked, op: pixels.id },
  ]) {
    const bad = structuredClone(layout);
    bad.interface.pages['0'].elements['#1'] = invalid;
    assert.equal((await save(bad)).status, 400);
  }
  const saved = await save(layout);
  assert.equal(saved.status, 200, JSON.stringify(saved.body));
  const exported = await h.call('POST', url + '/export', {
    revision: saved.body.revision,
    layoutRevision: saved.body.layoutRevision,
  });
  assert.equal(exported.status, 200, JSON.stringify(exported.body));
  assert.deepEqual(exported.body.layout.interface.pages['0'], page);
  assert.equal(exported.body.layout.interface.labels[control], 'Profondeur mix');
  assert.deepEqual(exported.body.graph, model.portable);
});

test('SC-VST · insertion et export autonome des huit effets stéréo', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const ids = ['scvst.direct.passe-bas-quatre-poles', ...[16, 19, 20, 21, 22, 23, 24].map((n) => 'scvst.acid' + n)];
  const template = 'standaloneEffects';
  const create = (width, effects) => h.call('POST', '/api/presets', { template, width, effects, name: 'Acid' });
  assert.equal((await create(1, ids)).status, 400);
  assert.equal((await create(2, ['inputCompressor'])).status, 400);
  for (const id of ids) {
    const created = await create(2, [id]);
    assert.equal(created.status, 201, JSON.stringify(created.body));
    const url = '/api/models/' + created.body.id;
    const { body: model } = await h.call('GET', url);
    assert.equal(model.deliveryTarget, 'standalone', JSON.stringify(model.problems ?? model.error));
    const saved = await h.call('PUT', url + '/layout', {
      revision: model.revision,
      layoutRevision: '',
      layout: model.proposal,
      icon: '',
    });
    assert.equal(saved.status, 200, JSON.stringify(saved.body));
    const exported = await h.call('POST', url + '/export', {
      revision: saved.body.revision,
      layoutRevision: saved.body.layoutRevision,
    });
    assert.equal(exported.status, 200, JSON.stringify(exported.body));
    const { graph } = exported.body;
    assert.equal(graph.host, undefined);
    const [lane] = graph.lanes;
    assert.deepEqual(lane.inputs, [1, 2]);
    assert.equal(lane.destinations[0].physical, 1);
    assert.equal(lane.destinations[0].width, 2);
    assert.equal(lane.ops[0].kind, 'input');
    assert.equal(graph.defs[lane.ops[1].def].faust.id, id);
  }
});

test('collection : copie stéréo historique et circuit éditable, sans réécriture du modèle source', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const create = (body) => h.call('POST', '/api/presets', body);
  const old = await create({
    name: 'Stéréo historique',
    template: 'vst3',
    width: 2,
    effects: ['faust.lowend', 'output.eq'],
  });
  assert.equal(old.status, 201, JSON.stringify(old.body));
  const file = h.presets.fileOf(old.body.id);
  const before = fs.readFileSync(file);
  const original = JSON.parse(before);
  const copied = await create({ name: 'Variante libre', template: 'circuitCopy', presetId: old.body.id });
  assert.equal(copied.status, 201, JSON.stringify(copied.body));
  assert.equal(copied.body.circuit, true);
  assert.notEqual(copied.body.id, old.body.id);
  const lanesUrl = '/api/lanes?model=' + copied.body.id;
  const lanes = (await h.call('GET', lanesUrl)).body;
  const bus = lanes.find((l) => l.kind === 'bus');
  assert.deepEqual(
    bus.steps.map((s) => s.id),
    original.content.lanes[0].steps.map((s) => s.id),
  );
  assert.equal(lanes.find((l) => l.kind === 'entry').destinations[0].laneId, bus.id);
  assert.equal(bus.destinations[0].laneId, lanes.find((l) => l.kind === 'exit').id);
  const native = bus.steps.find((s) => s.type === 'faust');
  const edit = await h.call('PATCH', '/api/lanes/' + bus.id + '/steps/' + native.id + '?model=' + copied.body.id, {
    revision: bus.revision,
    values: { mix: 35 },
  });
  assert.equal(edit.status, 200, JSON.stringify(edit.body));
  const copy = await create({ name: 'Copie deuxième génération', template: 'circuitCopy', presetId: copied.body.id });
  assert.equal(copy.status, 201, JSON.stringify(copy.body));
  const payload = (id) => JSON.parse(fs.readFileSync(h.presets.fileOf(id))).content;
  assert.deepEqual(payload(copy.body.id), payload(copied.body.id));
  assert.equal(payload(copy.body.id).lanes.find((l) => l.kind === 'bus').steps[0].values.mix, 35);
  const copyLane = payload(copy.body.id).lanes.find((l) => l.kind === 'bus');
  const nativeStep = copyLane.steps[0];
  const nativeUrl = '/api/lanes/' + copyLane.id + '/steps/' + nativeStep.id + '?model=' + copy.body.id;
  const modulation = [{ source: 'lfo', parameter: 'mix', rateHz: 1.25, depth: -10 }];
  const modulated = await h.call('PATCH', nativeUrl, { revision: copyLane.revision, modulation });
  assert.equal(modulated.status, 200, JSON.stringify(modulated.body));
  const profile = await h.call('PATCH', nativeUrl, {
    revision: modulated.body.lane.revision,
    profile: 'Deep Bass',
  });
  assert.equal(profile.status, 200, JSON.stringify(profile.body));
  assert.equal(profile.body.lane.steps[0].id, nativeStep.id);
  assert.equal(profile.body.lane.steps[0].profile, 'Deep Bass');
  assert.equal(profile.body.lane.steps[0].values.crossover, 100);
  assert.deepEqual(profile.body.lane.steps[0].modulation, modulation);
  assert.equal(
    (await h.call('PATCH', nativeUrl, { revision: profile.body.lane.revision, profile: 'absent' })).status,
    400,
  );
  const reset = await h.call('PATCH', nativeUrl, { revision: profile.body.lane.revision, profile: null });
  assert.equal(reset.status, 200, JSON.stringify(reset.body));
  assert.equal(reset.body.lane.steps[0].profile, undefined);
  assert.equal(reset.body.lane.steps[0].id, nativeStep.id);
  assert.equal(payload(copied.body.id).lanes.find((l) => l.kind === 'bus').steps[0].values.mix, 35);
  assert.deepEqual(fs.readFileSync(file), before);
  const modelList = (await h.call('GET', '/api/presets')).body;
  assert.equal(modelList.find((p) => p.id === old.body.id).circuitTemplate, true);
  const mono = await create({ name: 'Mono historique', template: 'vst3', width: 1, effects: ['inputCompressor'] });
  assert.equal(mono.status, 201, JSON.stringify(mono.body));
  assert.equal((await create({ name: 'Mono refusé', template: 'circuitCopy', presetId: mono.body.id })).status, 400);
});

test('Studio des nouveaux circuits : les valeurs restent celles de la chaîne, pour les deux cibles', async (t) => {
  const h = await startHarness({
    engineOptions: {
      timoxVasio: {
        ...fakeTimoxVasio(),
        physicalOutputs: async () => ({
          driverId: 'drv',
          driverName: 'Interface',
          pairs: [],
          channels: Array.from({ length: 10 }, (_, i) => i + 1),
        }),
      },
    },
  });
  t.after(() => h.close());
  assert.equal((await h.call('POST', '/api/sources', { firstChannel: 5, width: 2 })).status, 201);
  const sourceId = h.engine.session().sources[0].id;
  for (const template of ['vst3Circuit', 'standaloneCircuit']) {
    const created = await h.call('POST', '/api/presets', {
      name: template,
      template,
      ...(template === 'standaloneCircuit' && { sourceId, outputPorts: [{ firstChannel: 7, width: 2 }] }),
    });
    assert.equal(created.status, 201, JSON.stringify(created.body));
    const { id } = created.body;
    const call = (method, suffix, body) => h.call(method, '/api/lanes' + suffix + '?model=' + id, body);
    const [entry, exit] = (await call('GET', '')).body;
    const send = (laneId) => ({
      kind: 'lane',
      laneId,
      levelDb: 0,
      mute: false,
      channelMap: [
        { from: 1, to: 1 },
        { from: 2, to: 2 },
      ],
    });
    const bus = await call('POST', '', { name: 'Effets', width: 2, destinations: [send(exit.id)] });
    assert.equal(bus.status, 201);
    assert.equal(
      (
        await call('PUT', '/' + entry.id + '/destinations', {
          revision: entry.revision,
          destinations: [send(bus.body.id)],
        })
      ).status,
      200,
    );
    const effect = await call('POST', '/' + bus.body.id + '/steps', {
      type: 'effect',
      selection: 'faust.lowend',
      revision: 1,
    });
    assert.equal(effect.status, 200, JSON.stringify(effect.body));
    const step = effect.body.lane.steps[0];
    assert.equal(
      (
        await call('PATCH', '/' + bus.body.id + '/steps/' + step.id, {
          revision: effect.body.lane.revision,
          values: { mix: 35 },
        })
      ).status,
      200,
    );
    const route = '/' + bus.body.id + '/steps';
    const added = await call('POST', route, {
      type: 'selector',
      mode: 'wetDry',
      pointB: 'entry',
      after: step.id,
      revision: (await call('GET', '/' + bus.body.id)).body.revision,
    });
    assert.equal(added.status, 200, JSON.stringify(added.body.error));
    const wet = added.body.lane.steps.at(-1);
    const changed = await call('PATCH', route + '/' + wet.id, {
      revision: added.body.lane.revision,
      settings: { wetPct: 37 },
    });
    assert.equal(changed.status, 200, JSON.stringify(changed.body.error));
    const url = '/api/models/' + id;
    if (template === 'vst3Circuit') {
      const current = (await h.call('GET', url + '/circuit')).body;
      assert.equal(current.publicInterface.exposureMode, 'automatic');
    }
    const model = (await h.call('GET', url)).body;
    assert.ok(model.bricks.find((f) => f.id === 'wetDry').params.some((p) => p.key === 'wetDry.wetPct'));
    const sum = model.portable.lanes.flatMap((l) => l.ops).find((op) => op.id === wet.id);
    assert.deepEqual(sum.args, { wetPct: 37 });
    const key = model.bricks.flatMap((f) => f.params).find((p) => p.key.endsWith('.mix')).key;
    const layout = structuredClone(model.proposal);
    layout.interface ??= {};
    layout.interface.constants = [key];
    const draft = { revision: model.revision, layoutRevision: '', layout, icon: '' };
    const sourceFile = h.presets.fileOf(id);
    const before = fs.readFileSync(sourceFile);
    const bad = structuredClone(draft);
    bad.layout.interface.values = { [key]: 25 };
    const rejected = await h.call('PUT', url + '/layout', bad);
    assert.equal(rejected.status, 400, JSON.stringify(rejected.body));
    assert.equal(model.circuit, true);
    assert.deepEqual(fs.readFileSync(sourceFile), before);
    assert.equal((await h.call('GET', url)).body.maquette.layoutRevision, '');
    const saved = await h.call('PUT', url + '/layout', draft);
    assert.equal(saved.status, 200, JSON.stringify(saved.body));
    const exported = await h.call('POST', url + '/export', {
      revision: model.revision,
      layoutRevision: saved.body.layoutRevision,
    });
    assert.equal(exported.status, 200, JSON.stringify(exported.body));
    assert.deepEqual(exported.body.graph, model.portable);
    assert.deepEqual(exported.body.layout, layout);
    if (template === 'vst3Circuit') {
      const flags = exported.body.hostInterface;
      assert.equal(flags.find((p) => p.identity === JSON.stringify([step.id, 'mix'])).automatable, false);
      assert.equal(flags.find((p) => p.identity === JSON.stringify([wet.id, 'wetPct'])).automatable, true);
      // Empty legacy layout means the default family renderer (not an empty
      // explicit canvas). It displays the mix again.
      const defaults = await h.call('PUT', url + '/layout', { ...saved.body, layout: {} });
      assert.equal(defaults.status, 200, JSON.stringify(defaults.body));
      const defaultExport = await h.call('POST', url + '/export', {
        revision: model.revision,
        layoutRevision: defaults.body.layoutRevision,
      });
      assert.equal(defaultExport.status, 200, JSON.stringify(defaultExport.body));
      const published = (await h.call('GET', url + '/circuit')).body.publicInterface.parameters;
      assert.deepEqual(
        new Set(published.map((p) => JSON.stringify([p.targets[0].instanceId, p.targets[0].parameterId]))),
        new Set(defaultExport.body.hostInterface.filter((p) => p.automatable).map((p) => p.identity)),
      );
      assert.ok(
        defaultExport.body.hostInterface.find((p) => p.identity === JSON.stringify([step.id, 'mix'])).automatable,
      );
    }
    assert.deepEqual(fs.readFileSync(sourceFile), before);
  }
});

test('nouveau circuit standalone : seuls les canaux physiques annoncés sont utilisables, sans plafond DJ', async (t) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'mx-circuit-ports-'));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  let count = 13;
  const windowsAudio = new WindowsAudio(dir, async (action) =>
    action === 'list' ? { drivers: ['Interface'] } : { inputs: 8, outputs: count, sampleRate: 48000, bufferFrames: 64 },
  );
  const h = await startHarness({ running: false, engineOptions: { windowsAudio } });
  t.after(() => h.close());
  const source = await h.call('POST', '/api/sources', { firstChannel: 1, width: 2 });
  assert.equal(source.status, 201);
  const create = (firstChannel, width) =>
    h.call('POST', '/api/presets', {
      name: 'Circuit',
      template: 'standaloneCircuit',
      sourceId: h.engine.session().sources[0].id,
      outputPorts: [{ firstChannel, width }],
    });
  assert.equal((await create(1, 2)).status, 400);
  assert.equal((await h.call('GET', '/api/presets')).body.length, 0);
  assert.equal((await h.call('PUT', '/api/engine/audio', { driver: 'Interface', only: null })).status, 200);
  assert.deepEqual(
    (await h.call('GET', '/api/outputs/physical')).body.channels,
    Array.from({ length: 13 }, (_, i) => i + 1),
  );
  assert.equal((await create(13, 2)).status, 400);
  const ok = await create(12, 2);
  assert.equal(ok.status, 201, JSON.stringify(ok.body));
  assert.equal(h.presets.get(ok.body.id).content.lanes.find((l) => l.kind === 'exit').firstChannel, 12);
  count = 6;
  assert.equal((await h.call('PUT', '/api/engine/audio', { driver: 'Interface', only: null })).status, 200);
  assert.equal((await create(12, 2)).status, 400);
  assert.equal((await h.call('GET', '/api/presets')).body.length, 1);
  assert.equal(h.presets.get(ok.body.id).content.lanes.find((l) => l.kind === 'exit').firstChannel, 12);
});

test('nouveau circuit standalone : lecture physique fraîche, trous et capacité inconnue refusés', async (t) => {
  let channels = [1, 2, 9, 10, 12];
  const h = await startHarness({
    running: false,
    engineOptions: {
      timoxVasio: {
        ...fakeTimoxVasio(),
        physicalOutputs: async () => ({ driverId: 'drv', driverName: 'Interface', pairs: [], channels }),
      },
    },
  });
  t.after(() => h.close());
  const source = await h.call('POST', '/api/sources', { firstChannel: 1, width: 2 });
  assert.equal(source.status, 201);
  const data = { name: 'Circuit', template: 'standaloneCircuit', sourceId: h.engine.session().sources[0].id };
  const create = (firstChannel, width) =>
    h.call('POST', '/api/presets', { ...data, outputPorts: [{ firstChannel, width }] });
  assert.deepEqual((await h.call('GET', '/api/outputs/physical')).body.channels, channels);
  assert.equal((await create(10, 2)).status, 400);
  const draft = await h.call('POST', '/api/presets', {
    ...data,
    draft: true,
    outputPorts: [{ firstChannel: 9, width: 2 }],
  });
  assert.equal(draft.status, 201, JSON.stringify(draft.body));
  const graph = (await h.call('GET', '/api/lanes?model=' + draft.body.id)).body;
  const bus = graph.find((lane) => lane.kind === 'bus');
  assert.equal(graph.find((lane) => lane.kind === 'entry').destinations[0].laneId, bus.id);
  assert.equal(bus.destinations[0].laneId, graph.find((lane) => lane.kind === 'exit').id);
  assert.equal((await create(12, 1)).status, 201);
  channels = [];
  assert.equal((await create(1, 2)).status, 400);
  assert.equal((await h.call('GET', '/api/presets')).body.length, 1);
});

test('fermer une carte ne modifie la session que sur décision explicite', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const post = (body) => h.call('POST', '/api/presets', body);
  const decide = (id, action) => h.call('POST', '/api/presets/' + id + '/session', { action });
  const fresh = await post({ name: 'Sans suite', template: 'vst3Circuit', draft: true });
  assert.equal(fresh.status, 201, JSON.stringify(fresh.body));
  const graph = (await h.call('GET', '/api/lanes?model=' + fresh.body.id)).body;
  const bus = graph.find((lane) => lane.kind === 'bus');
  assert.equal(graph.find((lane) => lane.kind === 'entry').destinations[0].laneId, bus.id);
  assert.equal(bus.destinations[0].laneId, graph.find((lane) => lane.kind === 'exit').id);
  assert.deepEqual(h.presets.list(), []);
  assert.equal((await decide(fresh.body.id, 'discard')).status, 200);
  assert.equal((await decide(fresh.body.id, 'save')).status, 404);
  const base = await post({ name: 'Original', template: 'vst3', width: 2, effects: ['faust.lowend'] });
  const work = await post({ name: 'Travail', template: 'circuitCopy', presetId: base.body.id, draft: true });
  const { savedId } = (await decide(work.body.id, 'saveClose')).body;
  const before = fs.readFileSync(h.presets.fileOf(savedId));
  const open = async () => (await decide(savedId, 'open')).body.id;
  const edit = async (id, mix) => {
    const lanes = (await h.call('GET', '/api/lanes?model=' + id)).body;
    const lane = lanes.find((l) => l.kind === 'bus');
    const changed = await h.call('PATCH', '/api/lanes/' + lane.id + '/steps/' + lane.steps[0].id + '?model=' + id, {
      revision: lane.revision,
      values: { mix },
    });
    assert.equal(changed.status, 200, JSON.stringify(changed.body));
  };
  const id = await open();
  await edit(id, 23);
  assert.deepEqual(fs.readFileSync(h.presets.fileOf(savedId)), before);
  await decide(id, 'discard');
  assert.deepEqual(fs.readFileSync(h.presets.fileOf(savedId)), before);
  const saved = await open(),
    concurrent = await open();
  await edit(saved, 37);
  assert.equal((await decide(saved, 'save')).body.savedId, savedId);
  await edit(saved, 48);
  await decide(saved, 'discard');
  assert.equal(h.presets.read(savedId).content.lanes.find((l) => l.kind === 'bus').steps[0].values.mix, 37);
  assert.equal((await decide(concurrent, 'saveClose')).status, 409);
  assert.equal((await decide(concurrent, 'discard')).status, 200);
});
