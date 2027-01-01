import test from 'node:test';
import assert from 'node:assert/strict';
import { once, on } from 'node:events';
import { WebSocket } from 'ws';
import { startHarness, fakeTimoxVasio } from './helpers/api-harness.js';
import catalog from '../src/contract/sc-dsp.json' with { type: 'json' };
import { responseSettings } from '../src/runtime/measured-response.js';
import { laneSpectrumCode } from '../src/sc/commands.js';
import { materialize } from '../src/session/session-lanes.js';
import { Lanes } from '../src/contract/schemas.js';
import { mkdtemp, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

test('bibliothèque de variantes, solo et sélection A/B sur la révision confirmée', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.sourceWithStages({ firstChannel: 1, width: 2 });
  const models = (await h.call('GET', '/api/processing-variants?scope=source&stage=hp')).body;
  const copy = await h.call('POST', '/api/processing-variants', {
    variantId: models[0].id,
    name: 'Passe-haut de couloir',
  });
  assert.equal(copy.status, 201);
  let lane = (await h.call('GET', '/api/lanes')).body.find((l) => l.kind === 'source');
  const path = '/api/lanes/' + lane.id;
  const after = lane.steps.find((s) => s.stage === 'eq').id;
  const insert = (data) => h.call('POST', path + '/steps', { after, revision: lane.revision, ...data });
  assert.ok(lane.library.some((e) => e.variantId === copy.body.id));
  const placed = await insert({ type: 'processing', stage: 'hp', variantId: copy.body.id });
  assert.equal(placed.status, 200, JSON.stringify(placed.body));
  lane = placed.body.lane;
  const hp = lane.steps.find((s) => s.custom);
  assert.equal(hp.variant.formula, copy.body.formula);
  const select = await insert({ type: 'selector', pointB: 'entry', after: hp.id });
  assert.equal(select.status, 200, JSON.stringify(select.body));
  const selector = select.body.lane.steps.find((s) => s.type === 'selector');
  const switched = await h.call('PATCH', path + '/steps/' + selector.id, {
    revision: select.body.lane.revision,
    settings: { selectedB: true },
  });
  assert.equal(switched.status, 200, JSON.stringify(switched.body));
  assert.match(h.langs.at(-1).commands().at(-1), /~mxLaneChoice/);
  const solo = await h.call('PATCH', path + '/monitor', { revision: switched.body.lane.revision, solo: true });
  assert.equal(solo.body.lane.solo, true);
  assert.equal((await h.call('POST', path + '/undo', solo.body.inverse)).body.lane.solo, false);
  await h.engine.restart();
  assert.match(h.langs.at(-1).commands().join('\n'), /~mxLaneInstall/);
  const restored = (await h.call('GET', path)).body;
  assert.equal(restored.steps.find((s) => s.id === selector.id).selectedB, true);
  assert.deepEqual(restored.steps.find((s) => s.id === hp.id).variant, hp.variant);
});

test('répartiteurs, bandes et copies de traitements sont réversibles par révision', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.sourceWithStages({ firstChannel: 1, width: 2 });
  let lane = (await h.call('GET', '/api/lanes')).body.find((l) => l.kind === 'source');
  const path = '/api/lanes/' + lane.id;
  const insert = (body) => h.call('POST', path + '/steps', { revision: lane.revision, ...body });
  const after = lane.steps.find((s) => s.stage === 'eq').id;
  const first = await insert({ type: 'splitter', after, bands: 6 });
  assert.equal(first.status, 200, JSON.stringify(first.body));
  lane = first.body.lane;
  const splitter = lane.steps.find((s) => s.type === 'splitter');
  const sum = lane.steps.find((s) => s.splitterId === splitter.id);
  const cuts = path + '/steps/' + splitter.id + '/cuts';
  assert.equal((await h.call('POST', cuts, { revision: lane.revision, hz: 900 })).body.error.code, 'MAX_BANDS');
  assert.equal(
    (await h.call('DELETE', path + '/steps/' + sum.id + '?revision=' + lane.revision)).body.error.code,
    'SUM_REQUIRED',
  );
  const lanes = async () => (await h.call('GET', '/api/lanes')).body;
  const bands = (await lanes()).filter((l) => l.kind === 'band');
  assert.deepEqual(
    bands.map((l) => l.id),
    splitter.bands.map((b) => b.laneId),
  );
  assert.ok(bands.every((l) => l.parentLaneId === lane.id && l.splitterId === splitter.id && !l.destinations.length));
  assert.deepEqual(
    bands.map((l) => l.name),
    ['Bande 1', 'Bande 2', 'Bande 3', 'Bande 4', 'Bande 5', 'Bande 6'],
  );
  // Une bande est un couloir : mêmes opérations, à son propre chemin et avec sa propre révision.
  const at = (id) => '/api/lanes/' + id;
  const band = bands.at(-1);
  assert.equal(
    (await h.call('PUT', at(band.id) + '/destinations', { revision: band.revision, destinations: [] })).status,
    409,
  );
  const nested = await h.call('POST', at(band.id) + '/steps', {
    revision: band.revision,
    type: 'splitter',
    bands: 2,
    cuts: [9000],
  });
  assert.equal(nested.status, 200, JSON.stringify(nested.body));
  const inner = nested.body.lane.steps[0];
  const innerBand = (await lanes()).find((l) => l.id === inner.bands[0].laneId);
  assert.equal(innerBand.name, 'Bande 6.1');
  const deeper = await h.call('POST', at(innerBand.id) + '/steps', { revision: innerBand.revision, type: 'splitter' });
  assert.equal(deeper.body.error.code, 'MAX_DEPTH');
  const added = await h.call('POST', at(innerBand.id) + '/steps', {
    revision: innerBand.revision,
    type: 'processing',
    stage: 'eq',
  });
  assert.equal(added.status, 200, JSON.stringify(added.body));
  const custom = added.body.lane.steps[0];
  assert.equal(custom.custom, true);
  const modified = await h.call('PATCH', at(innerBand.id) + '/steps/' + custom.id, {
    revision: added.body.lane.revision,
    settings: { low: 0.66 },
  });
  assert.equal(modified.status, 200, JSON.stringify(modified.body));
  assert.equal((await h.call('POST', at(innerBand.id) + '/undo', added.body.inverse)).status, 409);
  const restored = await h.call('POST', at(innerBand.id) + '/undo', modified.body.inverse);
  assert.deepEqual(restored.body.lane.steps, added.body.lane.steps);
  // Solo et sourdine d'une bande : gains du sommateur, sans toucher aux envois des couloirs.
  const muted = await h.call('PATCH', at(innerBand.id) + '/monitor', {
    revision: restored.body.lane.revision,
    mute: true,
  });
  assert.equal(muted.body.lane.mute, true);
  // Le gain du sommateur se règle en place : le couloir n'est pas reconstruit.
  assert.match(
    h.langs.at(-1).commands().at(-1),
    /~mxLaneSet\.\("source", "src-1", "[^"]+#sum\d", \((left|right)Gain: 0\)\)/,
  );
  assert.doesNotMatch(h.langs.at(-1).commands().at(-1), /~mxLaneInstall/);
  assert.doesNotMatch(h.langs.at(-1).commands().at(-1), /~mxSetLaneSends/);
  // Retirer le répartiteur retire ses bandes, imbriquées comprises ; l'annulation les rétablit.
  const before = await lanes();
  lane = before.find((l) => l.id === lane.id);
  const removed = await h.call('DELETE', path + '/steps/' + splitter.id + '?revision=' + lane.revision);
  assert.equal(removed.status, 200);
  assert.ok(!removed.body.lane.steps.some((s) => s.id === sum.id));
  assert.ok(!(await lanes()).some((l) => l.kind === 'band'));
  const undone = await h.call('POST', path + '/undo', removed.body.inverse);
  assert.equal(undone.status, 200, JSON.stringify(undone.body));
  assert.deepEqual(undone.body.lane.steps, lane.steps);
  const after2 = (await lanes()).filter((l) => l.kind === 'band');
  assert.deepEqual(
    after2.map((l) => [l.id, l.steps]),
    before.filter((l) => l.kind === 'band').map((l) => [l.id, l.steps]),
  );
});

test('envois de source indépendants vers Master et Cue avec refus, reprise et annulation', async (t) => {
  let refuseMove = false;
  const h = await startHarness({
    lang: {
      reject: (code) => {
        if (!refuseMove || !code.includes('~mxReplaceSource.')) return null;
        refuseMove = false;
        return 'Déplacement refusé';
      },
    },
  });
  t.after(() => h.close());
  await h.sourceWithStages({ firstChannel: 1, width: 2 });
  const lanes = (await h.call('GET', '/api/lanes')).body;
  const lane = lanes.find((l) => l.kind === 'source');
  const path = '/api/lanes/' + lane.id + '/destinations';
  const sends = lanes
    .filter((l) => l.kind === 'output')
    .map((l) => ({ kind: 'lane', laneId: l.id, levelDb: -6, mute: l.outputId === 'cue' }));
  const apply = (d) => h.call('PUT', path, d);
  const changed = await apply(sends);
  assert.equal(changed.status, 200);
  assert.deepEqual(changed.body.lane.destinations, sends);
  assert.equal((await apply([sends[0], sends[0]])).status, 400);
  const gain = Math.fround(10 ** (-6 / 20));
  const assertInitialSends = (code, action) => {
    assert.ok(code.includes('~mx' + action));
    assert.ok(code.includes('masterSend: ' + gain + ', cueOverride: 0'));
    assert.doesNotMatch(code, /~mxSetLaneSends/);
    assert.ok(code.includes('~mxLinkNativeMeters.('), 'le nodeID du mix vient de changer');
  };
  await h.engine.restart();
  assertInitialSends(h.langs.at(-1).commands().join('\n'), 'AddSource');
  const moved = await h.call('PATCH', '/api/sources/' + lane.sourceId, { firstChannel: 3, width: 2 });
  assert.equal(moved.status, 200, JSON.stringify(moved.body));
  assertInitialSends(h.langs.at(-1).commands().at(-1), 'ReplaceSource');
  // Le rétablissement reconstruit éventuellement la source : il reçoit aussi ses valeurs confirmées.
  refuseMove = true;
  const before = h.engine.session();
  const refused = await h.call('PATCH', '/api/sources/' + lane.sourceId, { firstChannel: 5, width: 2 });
  assert.equal(refused.status, 502, JSON.stringify(refused.body));
  assert.deepEqual(h.engine.session(), before);
  assertInitialSends(h.langs.at(-1).commands().at(-1), 'ReplaceSource');
  const reordered = await apply([...sends].reverse());
  assert.equal(reordered.status, 200);
  const links = h.langs.at(-1).commands().at(-1);
  assert.ok(
    links.includes(
      `["${lane.sourceId}",["${lane.id}/destination/1","${lane.id}/destination/1","${lane.id}/destination/0","${lane.id}/destination/0"]]`,
    ),
  );
  assert.doesNotMatch(links, /~mxSetLaneSends/);
  const undo = await apply(changed.body.inverse);
  assert.deepEqual(undo.body.lane.destinations, lane.destinations);
  const removed = await h.call('DELETE', '/api/sources/' + lane.sourceId);
  assert.equal(removed.status, 204);
  const afterRemove = h.langs.at(-1).commands().at(-1).split('~mxLinkNativeMeters.(')[1];
  assert.ok(afterRemove, 'suppression du lien du nodeID retiré');
  assert.doesNotMatch(afterRemove, new RegExp(lane.id + '/destination/'));
});

test('réglages et contournements du couloir avec annulation exacte, y compris les bandes', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.sourceWithStages({ firstChannel: 1, width: 2 });
  const lanes = (await h.call('GET', '/api/lanes')).body;
  for (const [kind, stage, patch] of [
    ['source', 'smoothing', { settings: { amount: 0.73 } }],
    ['source', 'inputCompressor', { bypass: false }],
    ['source', 'bandCompressor', { bypass: false }],
    ['output', 'eq', { settings: { low: 0.65 } }],
  ]) {
    const lane = lanes.find((l) => l.kind === kind);
    const step = lane.steps.find((s) => s.stage === stage);
    const path = '/api/lanes/' + lane.id + '/steps/' + step.id;
    const changed = await h.call('PATCH', path, patch);
    assert.equal(changed.status, 200, JSON.stringify(changed.body));
    const actual = changed.body.lane.steps.find((s) => s.id === step.id);
    if ('bypass' in patch) assert.equal(actual.bypass, patch.bypass);
    else for (const [key, value] of Object.entries(patch.settings)) assert.equal(actual.settings[key], value);
    const restored = await h.call('PATCH', path, changed.body.inverse);
    assert.equal(restored.status, 200);
    assert.deepEqual(
      restored.body.lane.steps.find((s) => s.id === step.id),
      step,
    );
  }
});

test('les bus refusent les cycles et chaque répartiteur exige sa somme au même niveau', () => {
  const send = (laneId) => ({ kind: 'lane', laneId, levelDb: 0, mute: false });
  const bus = (id, target) => ({
    id,
    kind: 'bus',
    width: 1,
    name: id,
    revision: 1,
    steps: [],
    destinations: [{ ...send(target), channelMap: [{ from: 1, to: 1 }] }],
  });
  const output = {
    id: 'out',
    kind: 'output',
    outputId: 'master',
    name: 'Master',
    revision: 1,
    steps: [],
    destinations: [{ kind: 'physical', firstChannel: 1, width: 2 }],
  };
  const a = bus('a', 'b'),
    b = bus('b', 'out');
  const split = {
    id: 'split',
    type: 'splitter',
    bypass: false,
    bands: [
      { laneId: 'low', fromHz: 0, toHz: 500 },
      { laneId: 'high', fromHz: 500, toHz: 20000 },
    ],
  };
  const band = (id) => ({ id, kind: 'band', name: id, revision: 1, splitterId: 'split', steps: [], destinations: [] });
  const sum = { id: 'sum', type: 'sum', splitterId: 'split', bypass: false };
  let bands = [band('low'), band('high')];
  const valid = () => Lanes.safeParse([a, b, output, ...bands]).success;
  a.steps = [split, sum];
  assert.ok(valid());
  for (const steps of [[split], [sum], [sum, split], [split, { ...sum, splitterId: 'unknown' }]]) {
    a.steps = steps;
    assert.equal(valid(), false);
  }
  a.steps = [split, sum];
  // Bande manquante, orpheline, partagée ou munie d'une destination : refus.
  for (const variant of [
    [band('low')],
    [...bands, band('extra')],
    [band('low'), { ...band('high'), splitterId: 'other' }],
    [band('low'), { ...band('high'), destinations: [send('out')] }],
  ]) {
    bands = variant;
    assert.equal(valid(), false);
  }
  bands = [];
  a.steps = [];
  for (const target of ['a', 'b']) {
    b.destinations = [send(target)];
    assert.equal(valid(), false);
  }
});

test('déplacer les deux traitements, restaurer au démarrage et annuler par identifiant', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.sourceWithStages({ firstChannel: 1, width: 2 });
  const lane = (await h.call('GET', '/api/lanes')).body.find((l) => l.kind === 'source');
  const byStage = Object.fromEntries(lane.steps.map((step) => [step.stage, step.id]));
  const path = '/api/lanes/' + lane.id + '/steps/';
  const move = (stage, after) => h.call('PATCH', path + byStage[stage], { after });
  assert.ok(lane.moveTargets[byStage.smoothing].includes(byStage.eq));
  assert.ok(lane.moveTargets[byStage.eq].includes(byStage.input));
  assert.ok(!lane.moveTargets[byStage.smoothing].includes(byStage.mix));
  const first = await move('smoothing', byStage.eq);
  const stale = await h.call('PATCH', path + byStage.smoothing, { after: byStage.input, revision: lane.revision });
  assert.equal(stale.body.error.code, 'LANE_CHANGED');
  assert.equal(first.status, 200);
  assert.deepEqual(first.body.inverse, { after: byStage.input });
  const second = await move('inputCompressor', byStage.smoothing);
  assert.equal(second.status, 200);
  assert.deepEqual(
    second.body.lane.steps.slice(0, 4).map((s) => s.stage),
    ['input', 'eq', 'smoothing', 'inputCompressor'],
  );
  const graph = await h.call('GET', '/api/sources/' + lane.sourceId + '/processing-graph');
  assert.deepEqual(
    graph.body.map((s) => s.stage),
    second.body.lane.steps.map((s) => s.stage),
  );
  const preset = (await h.call('POST', '/api/presets', { name: 'Ordre modifié' })).body;
  await h.engine.restart();
  // Au démarrage, la mise en conformité impose l'ordre du couloir aux nœuds créés par ~mxAddSource.
  assert.match(
    h.langs.at(-1).commands().join('\n'),
    /~mxSourceApply\.\("src-1", \[\(op: \\ensure, .*\], \[\\input, \\inputGain, \\eq, \\smoothing, \\inputCompressor, /,
  );
  h.lang.reject = () => {
    h.lang.reject = null;
    return 'Refus audio';
  };
  assert.ok((await move('smoothing', byStage.input)).status >= 400);
  assert.deepEqual((await h.call('GET', '/api/lanes/' + lane.id)).body, second.body.lane);
  h.lang.reject = null;
  assert.equal(h.engine.state().status, 'running');
  assert.equal((await move('inputCompressor', second.body.inverse.after)).status, 200);
  const undone = await move('smoothing', first.body.inverse.after);
  assert.deepEqual(undone.body.lane.steps, lane.steps);
  assert.equal((await h.call('POST', '/api/presets/' + preset.id + '/apply')).status, 200);
  assert.deepEqual((await h.call('GET', '/api/lanes/' + lane.id)).body.steps, second.body.lane.steps);
});

test('destination physique par couloir, annulation et refus sans publication', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const limits = await h.call('GET', '/api/lanes/limits');
  assert.equal(limits.status, 200);
  assert.deepEqual(limits.body, {
    minBands: 2,
    maxBands: 6,
    maxPairs: 8,
    maxDepth: 2,
    minBandLevelDb: -60,
    maxBandLevelDb: 12,
    bandLevelStepDb: 0.5,
    minCutHz: 20,
    minDestinations: 0,
    sumRequired: true,
    cyclesAllowed: false,
  });
  const lane = (await h.call('GET', '/api/lanes')).body.find((l) => l.outputId === 'master');
  const path = '/api/lanes/' + lane.id + '/destinations';
  const changes = [];
  h.engine.on('lanes.changed', (data) => changes.push(data));
  const requested = [{ kind: 'physical', firstChannel: lane.destinations[0].firstChannel === 5 ? 7 : 5, width: 2 }];
  const applied = await h.call('PUT', path, requested);
  assert.equal(applied.status, 200);
  assert.deepEqual(applied.body.lane.destinations, requested);
  assert.deepEqual(applied.body.inverse, lane.destinations);
  const undone = await h.call('PUT', path, applied.body.inverse);
  assert.deepEqual(undone.body.lane.destinations, lane.destinations);
  assert.equal((await h.call('PUT', path, [])).body.error.code, 'NO_DESTINATION');
  h.lang.reject = () => 'Refus audio';
  assert.ok((await h.call('PUT', path, requested)).status >= 400);
  assert.deepEqual((await h.call('GET', '/api/lanes/' + lane.id)).body, undone.body.lane);
  assert.equal(changes.length, 2);
});

test('les couloirs restent lisibles moteur arrêté et un identifiant inconnu renvoie 404', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  assert.equal((await h.call('POST', '/api/sources', { name: 'A', firstChannel: 1, width: 2 })).status, 201);
  await h.engine.stop();
  const { status, body } = await h.call('GET', '/api/lanes');
  assert.equal(status, 200);
  assert.deepEqual(
    body
      .map((lane) => lane.outputId)
      .filter(Boolean)
      .sort(),
    ['cue', 'master'],
  );
  assert.ok(body.some((lane) => lane.kind === 'source'));
  for (const lane of body) {
    const detail = await h.call('GET', '/api/lanes/' + encodeURIComponent(lane.id));
    assert.deepEqual(detail.body, lane);
  }
  const unknown = await h.call('GET', '/api/lanes/inconnu');
  assert.equal(unknown.status, 404);
  assert.equal(unknown.body.error.code, 'NOT_FOUND');
});

test('la commande historique publie la révision confirmée sur le WebSocket, sans doublon ni événement sur refus', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const ws = new WebSocket('ws://127.0.0.1:' + h.port + '/api/ws');
  const first = once(ws, 'message', { signal: AbortSignal.timeout(3000) });
  await first;
  const changes = [];
  h.engine.on('lanes.changed', (data) => changes.push(data));
  const lane = (await h.call('GET', '/api/lanes')).body.find((lane) => lane.outputId === 'master');
  const route = '/api/outputs/master/eq';
  const low = lane.steps.find((step) => step.stage === 'eq').settings.low === 0.125 ? 0.25 : 0.125;
  const events = on(ws, 'message', { signal: AbortSignal.timeout(3000) });
  const publication = async () => {
    for await (const [raw] of events) {
      const message = JSON.parse(raw);
      if (message.type === 'lanes.changed') return message.data;
    }
  };
  assert.equal((await h.call('PATCH', route, { low })).status, 200);
  assert.deepEqual(await publication(), { laneId: lane.id, revision: lane.revision + 1 });
  const updated = (await h.call('GET', '/api/lanes/' + lane.id)).body;
  assert.equal(updated.steps.find((step) => step.stage === 'eq').settings.low, low);
  assert.deepEqual(changes, [{ laneId: lane.id, revision: lane.revision + 1 }]);
  assert.equal((await h.call('PATCH', route, { low })).status, 200);
  assert.ok((await h.call('PATCH', route, { low: 900 })).status >= 400);
  h.lang.reject = () => 'Refus audio';
  assert.ok((await h.call('PATCH', route, { low: 0.75 })).status >= 400);
  h.lang.reject = null;
  assert.deepEqual((await h.call('GET', '/api/lanes/' + lane.id)).body, updated);
  assert.equal(changes.length, 1);
});

test('retirer une source publie la dernière révision plus un et retire son couloir', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  assert.equal((await h.call('POST', '/api/sources', { name: 'A', firstChannel: 1, width: 2 })).status, 201);
  const source = (await h.call('GET', '/api/lanes')).body.find((lane) => lane.kind === 'source');
  const events = [];
  h.engine.on('lanes.changed', (data) => events.push(data));
  assert.equal((await h.call('DELETE', '/api/sources/' + source.sourceId)).status, 204);
  assert.deepEqual(events, [{ laneId: source.id, revision: source.revision + 1 }]);
  assert.equal((await h.call('GET', '/api/lanes/' + source.id)).status, 404);
});

test('bus multicanaux, matrice explicite et cycle refusé avant mutation', async (t) => {
  let refuseMatrix = false;
  const h = await startHarness({
    lang: {
      reject: (code) => {
        if (!refuseMatrix || !code.includes('~mxApplyMatrix.')) return null;
        refuseMatrix = false;
        return 'Matrice refusée';
      },
    },
  });
  t.after(() => h.close());
  const send = (laneId, from, to) => ({ kind: 'lane', laneId, levelDb: -3, mute: false, channelMap: [{ from, to }] });
  const create = (width, destinations) => h.call('POST', '/api/lanes', { name: 'Aux', width, destinations });
  const first = await create(4, [send('lane-master', 4, 2)]);
  assert.equal(first.status, 201, JSON.stringify(first.body));
  const a = first.body;
  const second = await create(3, [send(a.id, 3, 4)]);
  assert.equal(second.status, 201, JSON.stringify(second.body));
  const b = second.body;
  const put = (id, rows) => h.call('PUT', '/api/lanes/' + id + '/destinations', rows);
  assert.equal((await put(a.id, [send(b.id, 1, 1)])).body.error.code, 'CYCLE');
  assert.equal((await create(1, [send('lane-master', 2, 1)])).status, 400);
  const route = (id) => '/api/lanes/' + id + '?revision=1';
  assert.equal((await h.call('DELETE', route(a.id))).body.error.code, 'BUS_IN_USE');
  assert.equal((await h.call('POST', '/api/sources', { firstChannel: 1, width: 3 })).status, 201);
  const source = (await h.call('GET', '/api/lanes')).body.find((l) => l.kind === 'source');
  assert.equal((await put(source.id, [send(b.id, 3, 2)])).status, 200);
  assert.equal((await h.call('PATCH', '/api/sources/' + source.sourceId, { width: 2 })).status, 400);
  const commands = () => h.langs.at(-1).commands();
  const beforeRename = commands().length;
  const renamed = await h.call('PATCH', '/api/sources/' + source.sourceId, { name: 'Source de matrice renommée' });
  assert.equal(renamed.status, 200);
  assert.equal(commands().length, beforeRename, 'pas de réapplication de la matrice pour un nom');
  const moved = await h.call('PATCH', '/api/sources/' + source.sourceId, { firstChannel: 4, width: 3 });
  assert.equal(moved.status, 200, JSON.stringify(moved.body));
  assert.match(commands().at(-1), /~mxReplaceSource.*~mxApplyMatrix/s);
  assert.equal((await put(source.id, [{ ...send(b.id, 3, 2), levelDb: -6 }])).status, 200);
  assert.match(commands().at(-1), /~mxApplyMatrix/);
  const confirmed = h.engine.session();
  refuseMatrix = true;
  const refused = await put(source.id, [{ ...send(b.id, 3, 2), levelDb: -9 }]);
  assert.equal(refused.status, 502);
  assert.deepEqual(h.engine.session(), confirmed);
  assert.match(commands().at(-1), /~mxApplyMatrix/);
  assert.ok(
    commands()
      .at(-1)
      .includes(String(Math.fround(10 ** (-6 / 20)))),
  );

  const outputs = [
    { kind: 'physical', firstChannel: 1, width: 2, mute: true },
    { kind: 'physical', firstChannel: 5, width: 2, levelDb: -6 },
  ];
  assert.equal((await put('lane-master', outputs)).status, 200);
  await h.engine.restart();
  assert.match(h.langs.at(-1).commands().join('\n'), /~mxApplyMatrix/);
  assert.deepEqual((await h.call('GET', '/api/lanes/lane-master')).body.destinations, outputs);
  assert.equal((await put(source.id, source.destinations)).status, 200);
  const removed = await h.call('DELETE', route(b.id));
  assert.equal(removed.status, 200);
  const recalled = await h.call('POST', '/api/lanes/' + b.id + '/undo', removed.body.inverse);
  assert.equal(recalled.status, 200, JSON.stringify(recalled.body));
  assert.deepEqual(recalled.body.lane.destinations, removed.body.lane.destinations);
  assert.equal((await h.call('DELETE', '/api/lanes/' + b.id + '?revision=' + recalled.body.lane.revision)).status, 200);
  assert.equal((await h.call('DELETE', route(a.id))).status, 200);
});

test('une source et un transit peuvent être isolés, reconnectés et persistés sans créer de boucle', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const create = (name, destinations) => h.call('POST', '/api/lanes', { name, width: 2, destinations });
  const put = (id, rows) => h.call('PUT', '/api/lanes/' + id + '/destinations', rows);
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
  const a = await create('A', []);
  assert.equal(a.status, 201, JSON.stringify(a.body));
  const b = await create('B', [send(a.body.id)]);
  assert.equal(b.status, 201);
  assert.equal((await put(a.body.id, [send(b.body.id)])).body.error.code, 'CYCLE');
  const detached = await put(b.body.id, []);
  assert.equal(detached.status, 200);
  assert.deepEqual(detached.body.lane.destinations, []);
  assert.deepEqual(detached.body.inverse, [send(a.body.id)]);
  assert.equal((await put(a.body.id, [send(b.body.id)])).status, 200);
  assert.equal((await put(b.body.id, detached.body.inverse)).body.error.code, 'CYCLE');
  assert.equal((await put(a.body.id, [])).status, 200);
  assert.equal((await put(b.body.id, detached.body.inverse)).status, 200);
  assert.equal((await h.call('POST', '/api/sources', { name: 'Source', firstChannel: 1, width: 2 })).status, 201);
  const source = (await h.call('GET', '/api/lanes')).body.find((l) => l.kind === 'source');
  assert.equal((await put(source.id, [send(b.body.id)])).status, 200);
  const unplugged = await put(source.id, []);
  assert.equal(unplugged.status, 200);
  assert.deepEqual(unplugged.body.lane.destinations, []);
  assert.match(h.langs.at(-1).commands().join('\n'), /~mxApplyMatrix/);
  await h.engine.restart();
  assert.deepEqual((await h.call('GET', '/api/lanes/' + source.id)).body.destinations, []);
  assert.deepEqual((await h.call('GET', '/api/lanes/' + a.body.id)).body.destinations, []);
  assert.equal((await put(source.id, unplugged.body.inverse)).status, 200);
  assert.equal((await put('lane-master', [])).body.error.code, 'NO_DESTINATION');
});

test('sortie : déplacer un traitement natif en tête puis annuler', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const lane = (await h.call('GET', '/api/lanes')).body.find((l) => l.kind === 'output');
  const step = lane.steps.find((s) => s.stage === 'eq');
  assert.ok(lane.moveTargets[step.id].includes(null));
  const path = '/api/lanes/' + lane.id + '/steps/' + step.id;
  const moved = await h.call('PATCH', path, { after: null, revision: lane.revision });
  assert.equal(moved.status, 200, JSON.stringify(moved.body));
  assert.equal(moved.body.lane.steps[0].id, step.id);
  const restored = await h.call('PATCH', path, moved.body.inverse);
  assert.equal(restored.status, 200);
  assert.deepEqual(
    restored.body.lane.steps.map((s) => s.id),
    lane.steps.map((s) => s.id),
  );
});

test('répartiteur : coupure minimale de 20 Hz à la création et à l’ajout, limites publiées', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const lane = (await h.call('GET', '/api/lanes')).body.find((l) => l.outputId === 'master');
  const path = '/api/lanes/' + lane.id;
  const refused = await h.call('POST', path + '/steps', {
    type: 'splitter',
    bands: 2,
    cuts: [15],
    revision: lane.revision,
  });
  assert.equal(refused.status, 400);
  assert.match(refused.body.error.message, /20 Hz/);
  const split = await h.call('POST', path + '/steps', {
    type: 'splitter',
    bands: 2,
    cuts: [20],
    revision: lane.revision,
  });
  assert.equal(split.status, 200, JSON.stringify(split.body));
  const step = split.body.lane.steps.find((s) => s.type === 'splitter');
  assert.deepEqual(step.cutLimits.min, 20);
  const low = await h.call('POST', `${path}/steps/${step.id}/cuts`, { hz: 12, revision: split.body.lane.revision });
  assert.equal(low.status, 400);
  assert.match(low.body.error.message, /20 Hz/);
});

test('couloir vide : source neuve sans étage facultatif ; réactiver insère, retirer libère, annuler réinsère', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.call('POST', '/api/sources', { firstChannel: 1, width: 2 });
  let lane = (await h.call('GET', '/api/lanes')).body.find((l) => l.kind === 'source');
  const path = '/api/lanes/' + lane.id;
  const optional = lane.steps.filter((s) => !['input', 'mix'].includes(s.stage));
  assert.deepEqual(
    optional.map((s) => [s.stage, s.inserted, s.bypass, s.canRemove]),
    ['smoothing', 'inputCompressor', 'eq', 'hp', 'lp', 'pitch', 'bandCompressor'].map((st) => [st, false, true, false]),
  );
  // Seuls la lecture, le gain d'entrée et le mix sont mis en conformité à la création.
  assert.match(h.langs.at(-1).commands().join('\n'), /\(op: \\keep, keys: \[\\input, \\inputGain, \\mix\]\)/);
  const eq = optional.find((s) => s.stage === 'eq');
  const on = await h.call('PATCH', path + '/steps/' + eq.id, { revision: lane.revision, bypass: false });
  assert.equal(on.status, 200, JSON.stringify(on.body));
  assert.match(h.langs.at(-1).commands().at(-1), /\(op: \\create, key: \\eq, def: \\eqdirect, /);
  lane = on.body.lane;
  const inserted = lane.steps.find((s) => s.id === eq.id);
  assert.deepEqual([inserted.inserted, inserted.bypass, inserted.canRemove], [true, false, true]);
  const removed = await h.call('DELETE', `${path}/steps/${eq.id}?revision=${lane.revision}`);
  assert.equal(removed.status, 200, JSON.stringify(removed.body));
  assert.match(h.langs.at(-1).commands().at(-1), /\(op: \\free, key: \\eq\)/);
  assert.equal(removed.body.lane.steps.find((s) => s.id === eq.id).inserted, false);
  assert.equal(removed.body.inverse.settings.inserted, true);
  const back = await h.call('PATCH', path + '/steps/' + eq.id, {
    revision: removed.body.lane.revision,
    settings: removed.body.inverse.settings,
  });
  assert.equal(back.status, 200, JSON.stringify(back.body));
  assert.equal(back.body.lane.steps.find((s) => s.id === eq.id).inserted, true);
  assert.match(h.langs.at(-1).commands().at(-1), /\(op: \\create, key: \\eq, /);
  // L'entrée et le mix restent : ils ne se retirent pas.
  const input = lane.steps.find((s) => s.stage === 'input');
  assert.equal((await h.call('DELETE', `${path}/steps/${input.id}?revision=${back.body.lane.revision}`)).status, 400);
});

test('remplacer, dupliquer avec ses réglages et renommer un couloir', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.call('POST', '/api/sources', { name: 'Kick', firstChannel: 1, width: 2 });
  let lanes = (await h.call('GET', '/api/lanes')).body;
  const source = lanes.find((l) => l.kind === 'source');
  const master = lanes.find((l) => l.outputId === 'master');
  const input = source.steps.find((s) => s.stage === 'input');
  // Copie d'un compresseur d'entrée dans la source, puis remplacement par un égaliseur à la même place.
  const placed = await h.call('POST', `/api/lanes/${source.id}/steps`, {
    type: 'processing',
    stage: 'inputCompressor',
    after: input.id,
    revision: source.revision,
  });
  assert.equal(placed.status, 200, JSON.stringify(placed.body));
  const copy = placed.body.lane.steps.find((s) => s.custom);
  const index = placed.body.lane.steps.indexOf(copy);
  const replaced = await h.call('POST', `/api/lanes/${source.id}/steps/${copy.id}/replace`, {
    type: 'processing',
    stage: 'eq',
    revision: placed.body.lane.revision,
  });
  assert.equal(replaced.status, 200, JSON.stringify(replaced.body));
  const eq = replaced.body.lane.steps[index];
  assert.equal(eq.stage, 'eq');
  assert.ok(eq.custom);
  assert.ok(!replaced.body.lane.steps.some((s) => s.id === copy.id));
  // Une étape fixe ne se remplace pas.
  const fixed = await h.call('POST', `/api/lanes/${source.id}/steps/${input.id}/replace`, {
    type: 'processing',
    stage: 'eq',
    revision: replaced.body.lane.revision,
  });
  assert.equal(fixed.status, 400);
  // Dupliquer vers Master : même type, réglages de l'étape copiée.
  const lowFreq = 150;
  const duplicated = await h.call('POST', `/api/lanes/${master.id}/steps`, {
    type: 'processing',
    stage: 'eq',
    settings: { ...eq.settings, lowFreq },
    revision: master.revision,
  });
  assert.equal(duplicated.status, 200, JSON.stringify(duplicated.body));
  const twin = duplicated.body.lane.steps.find((s) => s.custom && s.stage === 'eq');
  assert.equal(twin.settings.lowFreq, lowFreq);
  assert.equal(twin.settings.inserted, true);
  // Renommer : un bus, une source ; une sortie a un nom fixe.
  const bus = await h.call('POST', '/api/lanes', {
    name: 'Bus A',
    width: 2,
    destinations: [
      {
        kind: 'lane',
        laneId: master.id,
        levelDb: 0,
        mute: false,
        channelMap: [
          { from: 1, to: 1 },
          { from: 2, to: 2 },
        ],
      },
    ],
  });
  assert.equal(bus.status, 201, JSON.stringify(bus.body));
  const renamedBus = await h.call('PATCH', `/api/lanes/${bus.body.id}`, {
    name: 'Batterie',
    revision: bus.body.revision,
  });
  assert.equal(renamedBus.status, 200, JSON.stringify(renamedBus.body));
  assert.equal(renamedBus.body.lane.name, 'Batterie');
  lanes = (await h.call('GET', '/api/lanes')).body;
  const current = lanes.find((l) => l.id === source.id);
  const renamedSource = await h.call('PATCH', `/api/lanes/${source.id}`, {
    name: 'Grosse caisse',
    revision: current.revision,
  });
  assert.equal(renamedSource.status, 200, JSON.stringify(renamedSource.body));
  assert.equal(renamedSource.body.lane.name, 'Grosse caisse');
  assert.equal((await h.call('GET', '/api/state')).body.sources[0].name, 'Grosse caisse');
  const masterNow = (await h.call('GET', `/api/lanes/${master.id}`)).body;
  assert.equal(
    (await h.call('PATCH', `/api/lanes/${master.id}`, { name: 'X', revision: masterNow.revision })).status,
    400,
  );
});

test('commande avant fader : choix, cycles, annulation, redémarrage et retrait', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.sourceWithStages({ firstChannel: 1, width: 2 });
  await h.sourceWithStages({ firstChannel: 3, width: 1 });
  const [a, b] = (await h.call('GET', '/api/lanes')).body.filter((l) => l.kind === 'source');
  const path = (l) => '/api/lanes/' + l.id;
  const set = (lane, sidechainSourceId) =>
    h.call('PATCH', path(lane) + '/monitor', { revision: lane.revision, sidechainSourceId });
  for (const id of [a.sourceId, 'src-999']) assert.equal((await set(a, id)).status, 400);
  const selected = await set(a, b.sourceId);
  assert.equal(selected.status, 200, JSON.stringify(selected.body));
  assert.equal(selected.body.lane.sidechainSourceId, b.sourceId);
  const code = () => h.langs.at(-1).commands().join('\n');
  assert.match(code(), /~mxSidechain\.\("src-1", "src-2"\)/);
  assert.equal((await set(b, a.sourceId)).status, 400);
  const undo = await h.call('POST', path(a) + '/undo', selected.body.inverse);
  assert.equal(undo.status, 200);
  assert.equal(undo.body.lane.sidechainSourceId, undefined);
  assert.match(code(), /~mxSidechain\.\("src-1", nil\)/);
  const reselected = await set(undo.body.lane, b.sourceId);
  assert.equal(reselected.status, 200);
  const commands = () => h.langs.at(-1).commands();
  const beforeRename = commands().length;
  const renamed = await h.call('PATCH', path(a), { revision: reselected.body.lane.revision, name: 'Piste renommée' });
  assert.equal(renamed.status, 200);
  assert.equal(commands().length, beforeRename, 'pas de réaffectation de la clé pour un nom');
  const keyMoved = await h.call('PATCH', '/api/sources/' + b.sourceId, { firstChannel: 5, width: 1 });
  assert.equal(keyMoved.status, 200, JSON.stringify(keyMoved.body));
  assert.match(commands().at(-1), /~mxReplaceSource.*~mxSidechain\.\("src-1", "src-2"\)/s);
  const targetMoved = await h.call('PATCH', '/api/sources/' + a.sourceId, { firstChannel: 3, width: 2 });
  assert.equal(targetMoved.status, 200, JSON.stringify(targetMoved.body));
  assert.match(commands().at(-1), /~mxReplaceSource.*~mxSidechain\.\("src-1", "src-2"\)/s);
  const current = (await h.call('GET', path(a))).body;
  const comp = current.steps.find((s) => s.stage === 'inputCompressor' && !s.custom);
  const removed = await h.call('DELETE', `${path(a)}/steps/${comp.id}?revision=${current.revision}`);
  assert.equal(removed.status, 200, JSON.stringify(removed.body));
  assert.doesNotMatch(commands().at(-1), /~mxSidechain/);
  assert.equal(removed.body.lane.sidechainSourceId, b.sourceId);
  const restored = await h.call('PATCH', `${path(a)}/steps/${comp.id}`, {
    revision: removed.body.lane.revision,
    settings: removed.body.inverse.settings,
  });
  assert.equal(restored.status, 200, JSON.stringify(restored.body));
  assert.match(commands().at(-1), /~mxSourceApply.*~mxSidechain\.\("src-1", "src-2"\)/s);

  await h.engine.restart();
  assert.match(code(), /~mxSidechain\.\("src-1", "src-2"\)/);
  assert.ok((await h.call('DELETE', '/api/sources/' + b.sourceId)).status < 300);
  assert.equal((await h.call('GET', path(a))).body.sidechainSourceId, undefined);
  assert.match(code(), /~mxSidechain\.\("src-1", nil\)/);
});

test('écrêteur insérable : contournement initial, seuil, courbe, ×2, reprise et retrait', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.sourceWithStages({ firstChannel: 1, width: 2 });
  const lane = (await h.call('GET', '/api/lanes')).body.find((l) => l.kind === 'source');
  const path = '/api/lanes/' + lane.id + '/steps';
  const after = lane.steps.find((s) => s.stage === 'bandCompressor').id;
  assert.ok(lane.library.find((o) => o.stage === 'laneClip').after.includes(after));
  const result = await h.call('POST', path, { revision: lane.revision, type: 'processing', stage: 'laneClip', after });
  assert.equal(result.status, 200, JSON.stringify(result.body));
  const clip = result.body.lane.steps.find((s) => s.stage === 'laneClip');
  assert.equal(clip.bypass, true);
  assert.deepEqual(clip.settings, { thresholdDb: 0, soft: false, startPct: 80, oversample: false });
  assert.equal(clip.gainReduction.target, clip.id);
  const edit = (body) => h.call('PATCH', path + '/' + clip.id, body);
  const last = () => h.langs.at(-1).commands().at(-1);
  for (const settings of [
    { thresholdDb: 1 },
    { thresholdDb: -81 },
    { soft: 1 },
    { startPct: -1 },
    { startPct: 101 },
    { oversample: 2 },
  ])
    assert.equal((await edit({ settings })).status, 400);
  assert.equal((await edit({ bypass: false })).status, 200);
  assert.match(last(), /kind: "laneClip".*startPct: 80/);
  assert.equal((await edit({ settings: { thresholdDb: -6, soft: true } })).status, 200);
  assert.match(last(), /~mxLaneSet.*thresholdDb: -6.*soft: 1/);
  assert.equal((await edit({ settings: { startPct: 65 } })).status, 200);
  assert.match(last(), /~mxLaneSet.*startPct: 65/);
  const changed = await edit({ settings: { oversample: true } });
  assert.equal(changed.status, 200);
  assert.match(last(), /kind: "laneClip2x"/);
  await h.engine.restart();
  assert.match(h.langs.at(-1).commands().join('\n'), /kind: "laneClip2x".*thresholdDb: -6.*soft: 1.*startPct: 65/);
  const bypass = await edit({ bypass: true });
  assert.equal(bypass.status, 200);
  assert.doesNotMatch(last(), /kind: "laneClip/);
  const removed = await h.call('DELETE', path + '/' + clip.id + '?revision=' + bypass.body.lane.revision);
  assert.equal(removed.status, 200);
  assert.ok(!removed.body.lane.steps.some((s) => s.id === clip.id));
});

test('signal de test : émission manuelle, mélange, remplacement, contournement et reprise silencieuse', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.sourceWithStages({ firstChannel: 1, width: 2 });
  const lane = (await h.call('GET', '/api/lanes')).body.find((l) => l.kind === 'source');
  const path = '/api/lanes/' + lane.id + '/steps';
  const after = lane.steps.find((s) => s.stage === 'eq').id;
  assert.ok(lane.library.find((o) => o.stage === 'laneTone').after.includes(after));
  const result = await h.call('POST', path, { revision: lane.revision, type: 'processing', stage: 'laneTone', after });
  assert.equal(result.status, 200, JSON.stringify(result.body));
  const tone = result.body.lane.steps.find((s) => s.stage === 'laneTone');
  assert.equal(tone.bypass, true);
  assert.deepEqual(tone.settings, { frequency: 1000, replace: false, fade: false, emitting: false });
  const edit = (body) => h.call('PATCH', path + '/' + tone.id, body);
  const last = () => h.langs.at(-1).commands().at(-1);
  const read = async () =>
    (await h.call('GET', '/api/lanes')).body.find((l) => l.id === lane.id).steps.find((s) => s.id === tone.id);
  for (const settings of [{ emitting: true }, { frequency: 19 }, { frequency: 20001 }, { fade: 1 }, { replace: 1 }])
    assert.equal((await edit({ settings })).status, 400);
  assert.equal((await edit({ bypass: false })).status, 200);
  assert.match(last(), /kind: "laneTone".*emitting: 0/);
  const response = () => responseSettings(h.engine.session(), lane.sourceId, false, {});
  assert.equal(response().stages.find((s) => s.stage === tone.id).neutral, true);
  const settings = { frequency: 440, replace: true, fade: true, emitting: true };
  assert.equal((await edit({ settings })).status, 200);
  assert.ok(response().excluded.some((e) => e.stage === tone.id && e.reason === 'testSignal'));
  assert.equal((await read()).settings.emitting, true);
  assert.match(last(), /~mxLaneSet.*frequency: 440.*replace: 1.*fade: 1.*emitting: 1/);
  assert.equal((await edit({ settings: { replace: false } })).status, 200);
  assert.match(last(), /~mxLaneSet.*replace: 0/);
  assert.equal((await edit({ settings: { emitting: false } })).status, 200);
  assert.match(last(), /~mxLaneSet.*emitting: 0/);
  assert.equal((await edit({ settings })).status, 200);
  assert.equal((await edit({ bypass: true })).status, 200);
  assert.doesNotMatch(last(), /kind: "laneTone"/);
  assert.equal((await read()).settings.emitting, false);
  assert.equal((await edit({ bypass: false })).status, 200);
  assert.equal((await edit({ settings })).status, 200);
  const preset = (await h.call('POST', '/api/presets', { name: 'Test en cours' })).body;
  assert.equal((await read()).settings.emitting, true);
  await h.engine.restart();
  assert.match(
    h.langs.at(-1).commands().join('\n'),
    /kind: "laneTone".*frequency: 440.*replace: 1.*fade: 1.*emitting: 0/,
  );
  assert.deepEqual((await read()).settings, { ...settings, emitting: false });
  assert.equal((await edit({ settings })).status, 200);
  assert.equal((await h.call('POST', '/api/presets/' + preset.id + '/apply')).status, 200);
  assert.deepEqual((await read()).settings, { ...settings, emitting: false });
});

test('répartiteur parallèle : copie du signal entier par branche, niveaux réglés en place, sans coupure', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.sourceWithStages({ firstChannel: 1, width: 2 });
  let lane = (await h.call('GET', '/api/lanes')).body.find((l) => l.kind === 'source');
  const path = '/api/lanes/' + lane.id;
  const offer = lane.library.find((e) => e.type === 'splitter' && e.mode === 'copy');
  assert.ok(offer, 'offre « Répartiteur parallèle » dans la bibliothèque');
  const after = lane.steps.find((s) => s.stage === 'eq').id;
  const refused = await h.call('POST', path + '/steps', {
    type: 'splitter',
    mode: 'copy',
    cuts: [500],
    after,
    revision: lane.revision,
  });
  assert.equal(refused.status, 400);
  const created = await h.call('POST', path + '/steps', {
    type: 'splitter',
    mode: 'copy',
    after,
    revision: lane.revision,
  });
  assert.equal(created.status, 200, JSON.stringify(created.body));
  lane = created.body.lane;
  const splitter = lane.steps.find((s) => s.type === 'splitter');
  assert.equal(splitter.mode, 'copy');
  assert.equal(splitter.canEditCuts, false);
  assert.equal(splitter.bands.length, 2);
  assert.ok(splitter.bands.every((b) => b.fromHz === splitter.bands[0].fromHz && b.toHz === splitter.bands[0].toHz));
  // Une copie par branche, sans filtre de séparation ni correction de phase.
  const install = h.langs.at(-1).commands().at(-1);
  assert.match(install, /~mxLaneInstall/);
  assert.equal(install.match(/kind: "laneTap"/g)?.length, 2);
  assert.doesNotMatch(install, /laneSplit|lanePhase/);
  const cut = await h.call('POST', `${path}/steps/${splitter.id}/cuts`, { hz: 500, revision: lane.revision });
  assert.equal(cut.status, 400);
  // Niveau de la branche traitée : gain du sommateur réglé en place.
  const branch = (await h.call('GET', '/api/lanes')).body.find((l) => l.id === splitter.bands[1].laneId);
  const at = '/api/lanes/' + branch.id + '/monitor';
  const quieter = await h.call('PATCH', at, { revision: branch.revision, levelDb: -6 });
  assert.equal(quieter.status, 200, JSON.stringify(quieter.body));
  assert.equal(quieter.body.lane.levelDb, -6);
  assert.match(h.langs.at(-1).commands().at(-1), /~mxLaneSet\.\("source", "src-1", "[^"]+#sum1", \(rightGain: 0\.501/);
  assert.equal((await h.call('PATCH', at, { revision: quieter.body.lane.revision, levelDb: -80 })).status, 400);
  const back = await h.call('POST', '/api/lanes/' + branch.id + '/undo', quieter.body.inverse);
  assert.equal(back.status, 200, JSON.stringify(back.body));
  assert.equal(back.body.lane.levelDb, undefined);
  // Le niveau ne se règle que sur une bande.
  const notBand = await h.call('PATCH', path + '/monitor', { revision: lane.revision, levelDb: -3 });
  assert.equal(notBand.status, 400);
});

test('lecteur de fichier : chemin vérifié, lecture en place, retour au début, lecture arrêtée au rechargement', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const dir = await mkdtemp(join(tmpdir(), 'scmixer-file-'));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const wav = join(dir, 'boucle.wav');
  await writeFile(wav, Buffer.alloc(44));
  await writeFile(join(dir, 'morceau.mp3'), Buffer.alloc(16));
  let lane = (await h.call('GET', '/api/lanes')).body.find((l) => l.outputId === 'master');
  const path = '/api/lanes/' + lane.id;
  assert.ok(lane.library.some((e) => e.stage === 'laneFile'));
  const added = await h.call('POST', path + '/steps', {
    type: 'processing',
    stage: 'laneFile',
    revision: lane.revision,
  });
  assert.equal(added.status, 200, JSON.stringify(added.body));
  lane = added.body.lane;
  const step = lane.steps.find((s) => s.stage === 'laneFile');
  assert.deepEqual(step.settings, { path: '', playing: false, loop: true, replace: false, levelDb: 0 });
  assert.equal(step.bypass, false);
  // Sans fichier, aucun nœud de lecture.
  assert.doesNotMatch(h.langs.at(-1).commands().join('\n'), /laneFile/);
  const at = path + '/steps/' + step.id;
  for (const [file, pattern] of [
    [join(dir, 'absent.wav'), /introuvable/],
    [join(dir, 'morceau.mp3'), /WAV, AIFF ou FLAC/],
    ['boucle.wav', /chemin complet/],
  ]) {
    const refused = await h.call('PATCH', at, { revision: lane.revision, settings: { path: file } });
    assert.equal(refused.status, 400, file);
    assert.match(JSON.stringify(refused.body), pattern);
  }
  const chosen = await h.call('PATCH', at, { revision: lane.revision, settings: { path: wav } });
  assert.equal(chosen.status, 200, JSON.stringify(chosen.body));
  const install = h.langs.at(-1).commands().at(-1);
  assert.match(install, /~mxLaneInstall/);
  assert.match(install, /kind: "laneFile"/);
  assert.ok(install.includes(JSON.stringify(wav)));
  const played = await h.call('PATCH', at, { revision: chosen.body.lane.revision, settings: { playing: true } });
  assert.equal(played.status, 200, JSON.stringify(played.body));
  assert.match(h.langs.at(-1).commands().at(-1), /~mxLaneSet\.\("output", "master", "[^"]+", \(playing: 1\)\)/);
  const restart = await h.call('POST', at + '/restart');
  assert.equal(restart.status, 204, JSON.stringify(restart.body));
  assert.match(h.langs.at(-1).commands().at(-1), /~mxLaneFileRestart\.\("output", "master", "[^"]+", \(/);
  // Un remplacement relayé par une page web ne peut pas choisir un fichier local, comme l'insertion.
  const foreign = await fetch(`http://127.0.0.1:${h.port}/api/lanes/${lane.id}/steps/${step.id}/replace`, {
    method: 'POST',
    headers: { 'content-type': 'application/json', origin: 'http://evil.example' },
    body: JSON.stringify({
      type: 'processing',
      stage: 'laneFile',
      settings: { path: wav },
      revision: played.body.lane.revision,
    }),
  });
  assert.equal(foreign.status, 400);
  assert.match(await foreign.text(), /fichier local/);
  await h.engine.restart();
  const reloaded = (await h.call('GET', path)).body.steps.find((s) => s.id === step.id);
  assert.equal(reloaded.settings.playing, false);
  assert.equal(reloaded.settings.path, wav);
});

test('enregistreur de fichier : démarrer, continuer quand le couloir change, arrêter, fermer au contournement et à l’arrêt', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const events = [];
  h.engine.on('laneRecording', (data) => events.push(data));
  let lane = (await h.call('GET', '/api/lanes')).body.find((l) => l.outputId === 'master');
  const path = '/api/lanes/' + lane.id;
  assert.ok(lane.library.some((e) => e.stage === 'laneRecord'));
  const added = await h.call('POST', path + '/steps', {
    type: 'processing',
    stage: 'laneRecord',
    revision: lane.revision,
  });
  assert.equal(added.status, 200, JSON.stringify(added.body));
  lane = added.body.lane;
  const step = lane.steps.find((s) => s.stage === 'laneRecord');
  assert.deepEqual(step.settings, { sampleFormat: 'int24' });
  assert.equal(step.bypass, false);
  assert.deepEqual(step.recording, { state: 'stopped', file: null });
  assert.match(h.langs.at(-1).commands().at(-1), /kind: "laneRecord"/);
  const at = path + '/steps/' + step.id;
  // Arrêter sans enregistrement : refus.
  assert.equal((await h.call('POST', at + '/record/stop')).status, 409);
  const started = await h.call('POST', at + '/record/start');
  assert.equal(started.status, 200, JSON.stringify(started.body));
  assert.equal(started.body.state, 'recording');
  assert.equal(started.body.sampleFormat, 'int24');
  assert.match(started.body.file, /Enregistrements[\\/]\d{4}-\d\d-\d\d_\d\d-\d\d-\d\d_couloir-Master\.wav$/);
  assert.match(
    h.langs.at(-1).commands().at(-1),
    /~mxLaneRecordStart\.\("output", "master", "[^"]+", "[^"]+_couloir-Master\.wav", "int24"\)/,
  );
  assert.equal(events.at(-1).state, 'recording');
  assert.equal(events.at(-1).laneId, lane.id);
  assert.equal((await h.call('POST', at + '/record/start')).status, 409);
  assert.equal((await h.call('GET', path)).body.steps.find((s) => s.id === step.id).recording.state, 'recording');
  // Un autre traitement ajouté au couloir : l'enregistrement continue.
  const clip = await h.call('POST', path + '/steps', {
    type: 'processing',
    stage: 'laneClip',
    revision: lane.revision,
  });
  assert.equal(clip.status, 200, JSON.stringify(clip.body));
  lane = clip.body.lane;
  assert.equal(lane.steps.find((s) => s.id === step.id).recording.state, 'recording');
  // Fichier fermé par scsynth sans que l'étape change (source reconstruite, préréglage) : la relecture des
  // enregistreurs après la mutation suivante l'annonce arrêté.
  h.langs.at(-1).laneRecords.clear();
  const tone = await h.call('POST', path + '/steps', {
    type: 'processing',
    stage: 'laneTone',
    revision: lane.revision,
  });
  assert.equal(tone.status, 200, JSON.stringify(tone.body));
  lane = tone.body.lane;
  for (let i = 0; i < 50 && h.engine.laneRecording(step.id).state === 'recording'; i++)
    await new Promise((resolve) => setTimeout(resolve, 10));
  assert.equal(h.engine.laneRecording(step.id).state, 'stopped');
  assert.equal(events.at(-1).state, 'stopped');
  assert.equal((await h.call('POST', at + '/record/start')).status, 200);
  const stopped = await h.call('POST', at + '/record/stop');
  assert.equal(stopped.status, 200, JSON.stringify(stopped.body));
  assert.equal(stopped.body.state, 'stopped');
  assert.match(stopped.body.file, /_couloir-Master\.wav$/);
  assert.match(h.langs.at(-1).commands().at(-1), /~mxLaneRecordStop\.\("output", "master", "[^"]+"\)/);
  // Taille WAV : l'enregistrement s'arrête de lui-même avant 4 Gio de données.
  assert.equal((await h.call('POST', at + '/record/start')).status, 200);
  await h.engine.tickLaneRecordings(performance.now() + 24 * 3600 * 1000);
  assert.equal(h.engine.laneRecording(step.id).state, 'stopped');
  assert.equal(h.engine.laneRecording(step.id).stopReason, 'sizeLimit');
  assert.match(h.langs.at(-1).commands().at(-1), /~mxLaneRecordStop/);
  // Contourner l'étape ferme le fichier : l'état passe à arrêté.
  assert.equal((await h.call('POST', at + '/record/start')).status, 200);
  const bypassed = await h.call('PATCH', at, { revision: lane.revision, bypass: true });
  assert.equal(bypassed.status, 200, JSON.stringify(bypassed.body));
  assert.equal(bypassed.body.lane.steps.find((s) => s.id === step.id).recording.state, 'stopped');
  assert.equal(events.at(-1).state, 'stopped');
  assert.equal((await h.call('POST', at + '/record/start')).status, 400);
  // Réactivé et relancé : l'arrêt du moteur ferme le fichier dans scsynth.
  await h.call('PATCH', at, { revision: bypassed.body.lane.revision, bypass: false });
  assert.equal((await h.call('POST', at + '/record/start')).status, 200);
  const lang = h.langs.at(-1);
  await h.engine.stop();
  assert.ok(lang.commands().some((c) => c.includes('~mxLaneRecordCloseAll')));
  assert.equal(h.engine.laneRecording(step.id).state, 'stopped');
});

test('rendu hors ligne : source fichier en pause, événement de fin, échec explicite, aucun DiskOut', async (t) => {
  const h = await startHarness({
    lang: { reject: (code) => (code.includes('lane-render.scd') ? 'Contrôle externe incompatible' : null) },
  });
  t.after(() => h.close());
  const dir = await mkdtemp(join(tmpdir(), 'mx-source-'));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const file = join(dir, 'piste.wav');
  await writeFile(file, Buffer.alloc(44));
  const source = (await h.call('POST', '/api/sources', { file: { path: file } })).body;
  const lanes = (await h.call('GET', '/api/lanes')).body;
  for (const lane of [lanes.find((l) => l.outputId === 'master'), lanes.find((l) => l.sourceId === source.id)]) {
    const base = '/api/lanes/' + lane.id;
    const added = await h.call('POST', base + '/steps', {
      type: 'processing',
      stage: 'laneRecord',
      after: lane.library.find((entry) => entry.stage === 'laneRecord').after.at(-1) ?? undefined,
      revision: lane.revision,
    });
    assert.equal(added.status, 200, JSON.stringify(added.body));
    const step = added.body.lane.steps.find((s) => s.stage === 'laneRecord');
    const at = base + '/steps/' + step.id + '/record/start';
    assert.equal((await h.call('POST', at, { offline: 'true' })).status, 400);
    if (lane.outputId) {
      assert.equal((await h.call('POST', at, { offline: true })).status, 400);
      continue;
    }
    assert.equal(step.recording.canRender, true);
    const events = on(h.engine, 'laneRecording');
    try {
      const start = await h.call('POST', at, { offline: true });
      assert.equal(start.status, 200, JSON.stringify(start.body));
      assert.equal(start.body.offline, true);
      assert.equal((await events.next()).value[0].state, 'recording');
      const end = (await events.next()).value[0];
      assert.equal(end.state, 'stopped');
      assert.match(end.error, /Contrôle externe/);
      assert.equal(end.file, null);
      assert.equal(
        h.langs
          .at(-1)
          .commands()
          .some((code) => code.includes('~mxLaneRecordStart')),
        false,
      );
      assert.deepEqual((await h.call('GET', '/api/sources/' + source.id)).body.file, source.file);
    } finally {
      await events.return();
    }
  }
});

test('rendu depuis un lecteur du couloir TimoxVasio : position, fichier et contournement', async (t) => {
  const h = await startHarness({
    lang: { reject: (code) => (code.includes('lane-render.scd') ? 'Fin du test lecteur' : null) },
  });
  t.after(() => h.close());
  const dir = await mkdtemp(join(tmpdir(), 'mx-reader-'));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const path = join(dir, 'boucle.wav');
  await writeFile(path, Buffer.alloc(44));
  await h.sourceWithStages({ firstChannel: 1, width: 2 });
  let lane = (await h.call('GET', '/api/lanes')).body.find((l) => l.kind === 'source');
  const base = '/api/lanes/' + lane.id + '/steps';
  async function add(stage, after) {
    const res = await h.call('POST', base, { type: 'processing', stage, after, revision: lane.revision });
    assert.equal(res.status, 200, JSON.stringify(res.body));
    const step = res.body.lane.steps.find((s) => !lane.steps.some((prev) => prev.id === s.id));
    lane = res.body.lane;
    return step.id;
  }
  const before = await add('laneRecord', lane.steps.find((s) => s.stage === 'input').id);
  const reader = await add('laneFile', before);
  const after = await add('laneRecord', reader);
  const available = (id) => lane.steps.find((s) => s.id === id).recording.canRender === true;
  async function change(edit) {
    const res = await h.call('PATCH', base + '/' + reader, { revision: lane.revision, ...edit });
    assert.equal(res.status, 200, JSON.stringify(res.body));
    lane = res.body.lane;
  }
  assert.equal(available(after), false);
  await change({ settings: { path } });
  assert.equal(available(before), false);
  assert.equal(available(after), true);
  assert.equal(lane.steps.find((s) => s.id === after).recording.readerId, reader);
  const render = (id) => h.call('POST', base + '/' + id + '/record/start', { offline: true });
  assert.equal((await render(before)).status, 400);
  await change({ bypass: true });
  assert.equal(available(after), false);
  assert.equal((await render(after)).status, 400);
  await change({ bypass: false });
  assert.equal((await render(after)).status, 200);
  assert.ok(
    h.langs
      .at(-1)
      .commands()
      .some((code) => code.includes('lane-render.scd') && code.includes(reader) && code.includes(after)),
  );
});

test('le lecteur du parent actualise le bouton de rendu dans une branche déjà ouverte', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const dir = await mkdtemp(join(tmpdir(), 'mx-parent-'));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const path = join(dir, 'boucle.wav');
  await writeFile(path, Buffer.alloc(44));
  await h.sourceWithStages({ firstChannel: 1, width: 2 });
  const source = (await h.call('GET', '/api/lanes')).body.find((l) => l.kind === 'source');
  const steps = '/api/lanes/' + source.id + '/steps';
  const insert = await h.call('POST', steps, {
    type: 'processing',
    stage: 'laneFile',
    after: source.steps.find((s) => s.stage === 'input').id,
    revision: source.revision,
  });
  const reader = insert.body.lane.steps.find((s) => s.stage === 'laneFile');
  const split = await h.call('POST', steps, {
    type: 'splitter',
    mode: 'copy',
    after: reader.id,
    revision: insert.body.lane.revision,
  });
  const band = '/api/lanes/' + split.body.lane.steps.find((s) => s.type === 'splitter').bands[0].laneId;
  const branch = (await h.call('GET', band)).body;
  const added = await h.call('POST', band + '/steps', {
    type: 'processing',
    stage: 'laneRecord',
    revision: branch.revision,
  });
  let previous = added.body.lane;
  let parent = (await h.call('GET', '/api/lanes/' + source.id)).body;
  const events = [];
  h.engine.on('lanes.changed', (e) => events.push(e));
  for (const [edit, enabled] of [
    [{ settings: { path } }, true],
    [{ bypass: true }, false],
    [{ bypass: false }, true],
  ]) {
    events.length = 0;
    const updated = await h.call('PATCH', steps + '/' + reader.id, { revision: parent.revision, ...edit });
    assert.equal(updated.status, 200, JSON.stringify(updated.body));
    parent = updated.body.lane;
    const current = (await h.call('GET', band)).body;
    assert.equal(current.steps.find((s) => s.stage === 'laneRecord').recording.canRender === true, enabled);
    assert.ok(current.revision > previous.revision);
    assert.ok(events.some((e) => e.laneId === current.id && e.revision === current.revision));
    previous = current;
  }
});

test('préchauffage de la mesure sans réglages temporaires sur les sources et les sorties', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.sourceWithStages({ firstChannel: 1, width: 4 });
  const session = h.engine.session();
  for (const id of ['master', 'cue', session.sources[0].id]) {
    const output = id === 'master' || id === 'cue';
    const settings = responseSettings(session, id, output);
    assert.deepEqual(settings, responseSettings(session, id, output, {}));
    assert.equal(settings.width, output ? 2 : 4);
  }
});

test('rendu Master : fichier et interpolation obligatoires, verrou, PANIC et annulation', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const dir = await mkdtemp(join(tmpdir(), 'master-input-'));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const file = join(dir, 'source.wav');
  await writeFile(file, Buffer.alloc(44));
  await h.sourceWithStages({ firstChannel: 1, width: 2 });
  const live = (await h.call('GET', '/api/lanes')).body.find((l) => l.kind === 'source');
  const source = (await h.call('POST', '/api/sources', { file: { path: file } })).body;
  const lane = (await h.call('GET', '/api/lanes')).body.find((l) => l.sourceId === source.id);
  assert.equal(lane.sourceFile, file);
  const other = join(dir, 'seconde.wav');
  await writeFile(other, Buffer.alloc(44));
  const changeFile = (path) => h.call('PATCH', '/api/sources/' + source.id, { file: { path } });
  assert.equal((await changeFile(other)).status, 200);
  const updated = (await h.call('GET', '/api/lanes/' + lane.id)).body;
  assert.equal(updated.sourceFile, other);
  assert.ok(updated.revision > lane.revision);
  assert.equal((await changeFile(file)).status, 200);
  const at = '/api/lanes/' + lane.id + '/render/';
  const data = { path: file, outputPath: join(dir, 'résultat.wav'), sampleFormat: 'float', interpolation: 'sinc' };
  assert.equal((await h.call('POST', '/api/lanes/' + live.id + '/render/start', data)).status, 400);
  assert.equal((await h.call('POST', at + 'start', { ...data, outputPath: file })).status, 409);
  for (const change of [
    { path: '' },
    { outputPath: undefined },
    { outputPath: 'relative.wav' },
    { outputPath: join(dir, 'test.txt') },
    { interpolation: undefined },
    { interpolation: 'invalid' },
    { sampleFormat: 'other' },
  ])
    assert.equal((await h.call('POST', at + 'start', { ...data, ...change })).status, 400);
  const master = (await h.call('GET', '/api/lanes')).body.find((l) => l.outputId === 'master');
  const base = '/api/lanes/' + master.id + '/steps';
  const added = await h.call('POST', base, { type: 'processing', stage: 'laneRecord', revision: master.revision });
  const recorder = base + '/' + added.body.lane.steps.find((s) => s.stage === 'laneRecord').id + '/record/';
  assert.equal((await h.call('POST', recorder + 'start')).status, 200);
  const saved = h.engine.session();
  const originalDiagnostic = h.engine.diagnostic;
  h.engine.diagnostic = async () => {
    throw Error('Échec simulé du rendu');
  };
  assert.equal((await h.call('POST', at + 'start', data)).status, 200);
  for (let i = 0; i < 100 && h.engine.state().masterRenderLane; i++)
    await new Promise((resolve) => setTimeout(resolve, 10));
  assert.equal(h.engine.state().masterRenderLane, undefined);
  assert.ok(
    h.langs
      .at(-1)
      .commands()
      .some((c) => c.includes('~mxServer.unmute')),
  );
  h.engine.diagnostic = originalDiagnostic;
  let release;
  const prepared = new Promise((resolve) => {
    release = resolve;
  });
  const original = h.engine.diagnostic.bind(h.engine);
  h.engine.diagnostic = (code) => (code.includes('lane-render.scd') ? prepared : original(code));
  const started = await h.call('POST', at + 'start', data);
  assert.equal(started.status, 200, JSON.stringify(started.body));
  try {
    assert.equal(started.body.file, data.outputPath);
    assert.ok(
      h.langs
        .at(-1)
        .commands()
        .some((c) => c.includes('~mxServer.mute')),
    );
    assert.equal(h.engine.state().masterRenderLane, lane.id);
    assert.equal(h.engine.state().runningLaneTakes.length, 1);
    assert.equal(h.engine.state().runningLaneTakes[0].laneId, master.id);
    assert.equal((await h.call('POST', recorder + 'stop')).status, 200);
    assert.deepEqual(h.engine.state().runningLaneTakes, []);
    assert.equal(h.engine.state().masterRenderLane, lane.id);
    assert.equal((await h.call('POST', '/api/processing/reset', {})).status, 409);
    assert.equal((await h.call('POST', '/api/processing/panic', { enabled: true })).status, 200);
    assert.equal(h.engine.state().panic, true);
    assert.equal((await h.call('POST', '/api/processing/panic', { enabled: false })).status, 409);
  } finally {
    const stopping = h.call('POST', at + 'stop', {});
    setTimeout(() => release('100|master|2|48000|100'), 100);
    const stopped = await stopping;
    assert.equal(stopped.status, 200, JSON.stringify(stopped.body));
    assert.equal(stopped.body.error, undefined);
  }
  assert.equal(h.engine.state().masterRenderLane, undefined);
  assert.equal(h.engine.state().panic, true);
  assert.ok(
    !h.langs
      .at(-1)
      .commands()
      .some((c) => c.includes('~mxOutputGroup.run(false)')),
  );
  assert.equal((await h.call('POST', '/api/processing/panic', { enabled: false })).status, 200);
  assert.ok(h.langs.at(-1).commands().at(-1).includes('~mxServer.unmute'));
  assert.deepEqual(h.engine.session(), saved);
});

test('Réglages indépendants des multibandes insérés sur deux paires stéréo', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.sourceWithStages({ firstChannel: 1, width: 4 });
  const lane = (await h.call('GET', '/api/lanes')).body.find((entry) => entry.kind === 'source');
  const split = await h.call('PATCH', '/api/lanes/' + lane.id + '/steps/' + lane.steps[0].id, {
    revision: lane.revision,
    pairRouting: { mode: 'separate', gain: 'unity' },
  });
  assert.equal(split.status, 200);
  const branches = split.body.lane.steps.find((step) => step.mode === 'pairs').bands;
  const inserted = [];
  for (const { laneId } of branches) {
    const branch = (await h.call('GET', '/api/lanes/' + laneId)).body;
    const r = await h.call('POST', '/api/lanes/' + laneId + '/steps', {
      revision: branch.revision,
      type: 'processing',
      stage: 'bandCompressor',
    });
    assert.equal(r.status, 200, JSON.stringify(r.body));
    inserted.push(r.body.lane.steps[0]);
  }
  const route = '/api/lanes/' + branches[0].laneId + '/steps/' + inserted[0].id;
  const first = await h.call('PATCH', route, { settings: { low: { slopeAbove: 0.6 } } });
  assert.equal(first.status, 200, JSON.stringify(first.body));
  const second = await h.call('PATCH', route, {
    settings: {
      low: { thresholdDb: -31, bypass: false },
      crossover: { lowMidFreq: 320 },
    },
  });
  assert.equal(second.status, 200, JSON.stringify(second.body));
  const { settings } = second.body.lane.steps[0];
  assert.deepEqual(settings.low, { ...inserted[0].settings.low, slopeAbove: 0.6, thresholdDb: -31, bypass: false });
  assert.deepEqual(settings.crossover, { ...inserted[0].settings.crossover, lowMidFreq: 320 });
  assert.deepEqual(settings.mid, inserted[0].settings.mid);
  assert.deepEqual(settings.high, inserted[0].settings.high);
  const untouched = await h.call('GET', '/api/lanes/' + branches[1].laneId);
  assert.deepEqual(untouched.body.steps[0].settings, inserted[1].settings);
  const invalid = await h.call('PATCH', route, { settings: { low: { thresholdDb: 'invalid' } } });
  assert.equal(invalid.status, 400);
  assert.deepEqual((await h.call('GET', '/api/lanes/' + branches[0].laneId)).body.steps[0].settings, settings);
});

test('Séparation de huit paires stéréo puis somme, refus de la neuvième', async (t) => {
  for (const width of [16, 18]) {
    const h = await startHarness();
    t.after(() => h.close());
    await h.sourceWithStages({ firstChannel: 1, width });
    const lane = (await h.call('GET', '/api/lanes')).body.find((l) => l.kind === 'source');
    const r = await h.call('PATCH', '/api/lanes/' + lane.id + '/steps/' + lane.steps[0].id, {
      pairRouting: { mode: 'separate', gain: 'unity' },
      revision: lane.revision,
    });
    if (width === 18) {
      assert.equal(r.status, 409);
      assert.match(r.body.error.message, /8 paires/);
      continue;
    }
    assert.equal(r.status, 200, JSON.stringify(r.body.error));
    const { steps, inputPairs } = r.body.lane;
    assert.deepEqual(inputPairs, [1, 3, 5, 7, 9, 11, 13, 15]);
    assert.equal(steps[1].mode, 'pairs');
    assert.equal(new Set(steps[1].bands.map((b) => b.laneId)).size, 8);
    assert.equal(steps[2].splitterId, steps[1].id);
    assert.match(h.langs.at(-1).commands().at(-1), /pairIndex.*7.*pairIndex.*8/s);
    materialize(h.engine.session());
  }
});

test('Entrée à quatre canaux : somme directe ou deux paires isolées puis somme obligatoire', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.sourceWithStages({ firstChannel: 1, width: 4 });
  let lane = (await h.call('GET', '/api/lanes')).body.find((l) => l.kind === 'source');
  const path = '/api/lanes/' + lane.id + '/steps/' + lane.steps[0].id;
  const set = async (pairRouting) => {
    const r = await h.call('PATCH', path, { pairRouting, revision: lane.revision });
    if (r.status === 200) lane = r.body.lane;
    return r.status;
  };
  assert.equal(await set({ mode: 'sum' }), 400);
  assert.equal(await set({ mode: 'sum', gain: 'average' }), 200);
  assert.equal(lane.steps[0].inputFold, 'average');
  const dsp = lane.steps.find((s) => s.canRouteChannels);
  assert.equal(dsp.routedWidth, 2);
  const old = structuredClone(h.engine.session());
  const selection = (s) => s.lanes.find((l) => l.id === lane.id).steps.find((step) => step.id === dsp.id);
  selection(old).channels = { first: 3, width: 2 };
  assert.deepEqual(selection(materialize(old)).channels, selection(old).channels);
  const wide = structuredClone(old);
  delete wide.lanes.find((l) => l.id === lane.id).steps[0].inputFold;
  assert.throws(() => materialize(old, wide), /sélection hors/);
  assert.equal(
    (
      await h.call('PATCH', '/api/lanes/' + lane.id + '/steps/' + dsp.id, {
        revision: lane.revision,
        channels: { first: 3, width: 2 },
      })
    ).status,
    400,
  );
  const inputId = lane.steps[0].id;
  assert.ok(laneSpectrumCode(h.engine.session(), [lane.id + '@' + inputId]).includes(',"' + inputId + '"]'));
  assert.ok(
    h.langs
      .at(-1)
      .commands()
      .at(-1)
      .includes('id: "' + inputId + '"'),
  );
  assert.match(h.langs.at(-1).commands().at(-1), /pairGain.*0\.5/);
  assert.equal(await set({ mode: 'separate', gain: 'unity' }), 200);
  assert.equal(lane.steps[0].inputFold, undefined);
  const split = lane.steps[1];
  assert.equal(split.mode, 'pairs');
  assert.equal(split.bands.length, 2);
  assert.equal(lane.steps[2].splitterId, split.id);
  assert.equal(split.canBypass, false);
  assert.deepEqual(lane.inputPairs, [1, 3]);
  const program = h.langs.at(-1).commands().at(-1);
  assert.ok(program.lastIndexOf('kind: "laneTap"') < program.indexOf('sumId: "' + lane.steps[2].id + '"'));
  assert.match(h.langs.at(-1).commands().at(-1), /pairIndex.*1.*pairIndex.*2/s);
  assert.equal(await set({ mode: 'all' }), 200);
  assert.ok(!lane.steps.some((s) => s.mode === 'pairs'));
  const r = await h.call('PATCH', '/api/sources/' + lane.sourceId, {
    inputs: [
      { first: 3, width: 2 },
      { first: 1, width: 2 },
    ],
  });
  assert.equal(r.status, 200, JSON.stringify(r.body));
  const changed = (await h.call('GET', '/api/lanes/' + lane.id)).body;
  assert.deepEqual(changed.inputPairs, [3, 1]);
  assert.ok(changed.revision > lane.revision);
});

test('les mêmes routes éditent un circuit enregistré sans toucher à la session active', async (t) => {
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
  const source = await h.call('POST', '/api/sources', { firstChannel: 5, width: 2 });
  assert.equal(source.status, 201);
  const sourceId = h.engine.session().sources[0].id;
  const live = structuredClone(h.engine.session());
  const commands = h.langs.at(-1).commands().length;
  const events = [];
  h.engine.on('lanes.changed', (event) => events.push(event));
  const modelEvents = [];
  h.engine.on('models.changed', (event) => modelEvents.push(event));
  const create = async (data) => {
    const result = await h.call('POST', '/api/presets', { name: 'Circuit', ...data });
    assert.equal(result.status, 201, JSON.stringify(result.body));
    return result.body.id;
  };
  const host = await create({ template: 'vst3Circuit' });
  const other = await create({ template: 'vst3Circuit' });
  const standalone = await create({
    template: 'standaloneCircuit',
    sourceId,
    outputPorts: [{ firstChannel: 7, width: 2 }],
  });
  const call = (method, suffix, body, model = host) =>
    h.call(method, '/api/lanes' + suffix + (suffix.includes('?') ? '&' : '?') + 'model=' + model, body);
  const rows = (await call('GET', '')).body;
  const [entry, exit] = rows;
  assert.deepEqual(
    rows.map((l) => [l.kind, l.width, l.steps, l.library, l.instrumented]),
    [
      ['entry', 2, [], [], undefined],
      ['exit', 2, [], [], undefined],
    ],
  );
  assert.equal((await call('GET', '', undefined, standalone)).body[1].firstChannel, 7);
  assert.equal(
    (await call('POST', '/' + entry.id + '/steps', { type: 'effect', selection: 'faust.lowend', revision: 1 })).status,
    400,
  );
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
  const oldModel = (await h.call('GET', '/api/models/' + host)).body;
  const added = await call('POST', '', { name: 'Transit', width: 2, destinations: [send(exit.id)] });
  assert.equal(added.status, 201, JSON.stringify(added.body));
  const updatedModel = (await h.call('GET', '/api/models/' + host)).body;
  assert.notEqual(updatedModel.revision, oldModel.revision);
  assert.equal(modelEvents.length, 1);
  assert.equal(modelEvents[0].id, host);
  assert.equal(modelEvents[0].maquette.revision, updatedModel.revision);
  assert.equal(modelEvents[0].revision, updatedModel.eventRevision);
  assert.equal(modelEvents[0].maquette.layoutRevision, '');
  assert.deepEqual(modelEvents[0].circuit, (await h.call('GET', '/api/models/' + host + '/circuit')).body);
  const laneId = added.body.id;
  const at = '/' + laneId;
  assert.ok(added.body.library.some((e) => e.selection === 'faust.lowend'));
  const connected = await call('PUT', '/' + entry.id + '/destinations', { revision: 1, destinations: [send(laneId)] });
  assert.equal(connected.status, 200);
  assert.equal(connected.body.lane.revision, 2);
  assert.deepEqual(events.at(-1), { laneId: entry.id, revision: 2, modelId: host });
  const count = events.length;
  const modelCount = modelEvents.length;
  assert.equal(
    (await call('PUT', at + '/destinations', { revision: 1, destinations: [send(laneId)] })).body.error.code,
    'CYCLE',
  );
  assert.equal(
    (await call('PUT', '/' + entry.id + '/destinations', { revision: 1, destinations: [] })).body.error.code,
    'LANE_CHANGED',
  );
  assert.equal(events.length, count);
  assert.equal(modelEvents.length, modelCount);
  const first = await call('POST', at + '/steps', { revision: 1, type: 'effect', selection: 'faust.lowend' });
  assert.equal(first.status, 200, JSON.stringify(first.body));
  const native = first.body.lane.steps[0];
  const updated = await call('PATCH', at + '/steps/' + native.id, {
    revision: first.body.lane.revision,
    values: { mix: 35 },
  });
  assert.equal(updated.status, 200, JSON.stringify(updated.body));
  const modulated = await call('PATCH', at + '/steps/' + native.id, {
    revision: updated.body.lane.revision,
    modulation: [{ source: 'lfo', parameter: 'threshold', rateHz: 2, depth: 2 }],
  });
  assert.equal(modulated.status, 200, JSON.stringify(modulated.body));
  assert.equal(
    (
      await call('PATCH', at + '/steps/' + native.id, {
        revision: modulated.body.lane.revision,
        values: { unknown: 1 },
      })
    ).status,
    400,
  );
  const restored = await call('POST', at + '/undo', modulated.body.inverse);
  assert.equal(restored.status, 200, JSON.stringify(restored.body));
  assert.equal(restored.body.lane.steps[0].modulation, undefined);
  assert.equal(restored.body.lane.steps[0].values.mix, 35);
  const compressor = (await h.call('GET', '/api/parameters')).body.source.inputCompressor.vst3Effect;
  const offer = restored.body.lane.library.find((entry) => entry.selection === compressor.variantId);
  assert.ok(offer, 'Le compresseur à clé externe doit être proposé par la bibliothèque VST3');
  assert.equal(offer.type, 'effect');
  assert.ok(offer.after.includes(native.id));
  const inserted = await call('POST', at + '/steps', {
    revision: restored.body.lane.revision,
    type: offer.type,
    selection: offer.selection,
    after: native.id,
  });
  assert.equal(inserted.status, 200, JSON.stringify(inserted.body));
  assert.equal(inserted.body.lane.steps[1].stage, compressor.variantId);
  const exported = (await h.call('GET', '/api/models/' + host)).body.portable;
  assert.deepEqual(exported.host.sidechain, { lane: entry.id, width: 2 });
  await call('PUT', at + '/destinations', { revision: inserted.body.lane.revision, destinations: [] });
  assert.deepEqual(h.presets.get(host).content.lanes.find((l) => l.id === laneId).destinations, []);
  assert.equal(h.presets.get(other).content.lanes.length, 2);
  assert.equal((await call('GET', '', undefined, 'preset-999')).status, 404);
  assert.equal((await call('PUT', '/beat', { mode: 'off' })).status, 400);
  assert.deepEqual(h.engine.session(), live);
  assert.equal(h.langs.at(-1).commands().length, commands);
  assert.ok(events.every((e) => e.modelId === host));
});

test('les circuits éditables conservent les noms Faust et le routage des variantes', async (t) => {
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
  const source = await h.call('POST', '/api/sources', { firstChannel: 5, width: 2 });
  assert.equal(source.status, 201);
  const sourceId = h.engine.session().sources[0].id;
  for (const template of ['vst3Circuit', 'standaloneCircuit']) {
    const created = await h.call('POST', '/api/presets', {
      name: template,
      template,
      ...(template === 'standaloneCircuit' && { sourceId, outputPorts: [{ firstChannel: 7, width: 2 }] }),
    });
    assert.equal(created.status, 201, JSON.stringify(created.body));
    const model = created.body.id;
    const call = (method, suffix, body) => h.call(method, '/api/lanes' + suffix + '?model=' + model, body);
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
    const added = await call('POST', '', { name: 'Transit', width: 2, destinations: [send(exit.id)] });
    assert.equal(added.status, 201);
    const at = '/' + added.body.id;
    assert.equal(
      (await call('PUT', '/' + entry.id + '/destinations', { revision: 1, destinations: [send(added.body.id)] }))
        .status,
      200,
    );
    const native = await call('POST', at + '/steps', {
      type: 'effect',
      selection: 'faust.lowendboostextended',
      revision: 1,
    });
    assert.equal(native.status, 200, JSON.stringify(native.body));
    const id = native.body.lane.steps[0].id;
    const patch = await call('PATCH', at + '/steps/' + id, {
      revision: native.body.lane.revision,
      values: { Boost: 12, Focus: 2, Frequency: 120 },
    });
    assert.equal(patch.status, 200, JSON.stringify(patch.body));
    const expected = { Boost: 12, Focus: 2, Frequency: 120 };
    assert.deepEqual(patch.body.lane.steps[0].values, expected);
    for (const values of [{ boost: 12 }, { Boost: 37 }, { Boost: 1e40 }, { Unknown: 1 }]) {
      assert.equal(
        (await call('PATCH', at + '/steps/' + id, { revision: patch.body.lane.revision, values })).status,
        400,
      );
    }
    const filterId = 'variant-' + catalog.effects.find((effect) => effect.id === 'gfx.lpf').uuid;
    const filter = added.body.library.find((offer) => offer.variantId === filterId);
    assert.ok(filter, JSON.stringify(added.body.library.map((o) => [o.selection, o.effectId])));
    const selected = await call('POST', at + '/steps', {
      type: 'effect',
      selection: filter.selection ?? filter.variantId,
      after: id,
      revision: patch.body.lane.revision,
    });
    assert.equal(selected.status, 200, JSON.stringify(selected.body));
    const step = selected.body.lane.steps[1];
    assert.equal(step.canRouteChannels, true);
    const routed = await call('PATCH', at + '/steps/' + step.id, {
      revision: selected.body.lane.revision,
      channels: { first: 2, width: 1 },
    });
    assert.equal(routed.status, 200, JSON.stringify(routed.body));
    assert.deepEqual(routed.body.lane.steps[1].channels, { first: 2, width: 1 });
    assert.deepEqual(h.presets.get(model).content.lanes.find((l) => l.id === added.body.id).steps[0].values, expected);
    const modelView = (await h.call('GET', '/api/models/' + model)).body;
    const ops = modelView.portable.lanes.find((lane) => lane.id === added.body.id).ops;
    const nativeOp = ops.find((op) => op.id === id);
    assert.deepEqual(nativeOp.args, expected);
    const op = ops.find((op) => op.id === step.id);
    assert.equal(op.args.mxFirst, 1);
    assert.equal(op.args.mxCount, 1);
    assert.equal(
      (
        await call('PATCH', at + '/steps/' + step.id, {
          revision: routed.body.lane.revision,
          channels: { first: 2, width: 2 },
        })
      ).status,
      400,
    );
    const reset = await call('PATCH', at + '/steps/' + step.id, {
      revision: routed.body.lane.revision,
      channels: null,
    });
    assert.equal(reset.status, 200, JSON.stringify(reset.body));
    assert.equal(reset.body.lane.steps[1].channels, undefined);
    const link = { sourceStep: step.id, sourceControl: 'mxVar0', targetControl: 'Boost', depth: -10 };
    const edit = (revision, parameterLinks) => call('PATCH', at + '/steps/' + id, { revision, parameterLinks });
    const revision = reset.body.lane.revision;
    if (template === 'standaloneCircuit') {
      assert.equal((await edit(revision, [link])).status, 400);
      continue;
    }
    assert.ok(step.hostParameters.controls.some((c) => c.control === link.sourceControl));
    assert.ok(reset.body.lane.steps[0].hostParameters.controls.some((c) => c.control === link.targetControl));
    for (const invalid of [
      [link, link],
      [{ ...link, sourceStep: id, sourceControl: 'Focus' }],
      [{ ...link, targetControl: 'unknown' }],
      [{ ...link, sourceControl: 'unknown' }],
    ])
      assert.equal((await edit(revision, invalid)).status, 400, JSON.stringify(invalid));
    const linked = await edit(revision, [link]);
    assert.equal(linked.status, 200, JSON.stringify(linked.body));
    const graph = (await h.call('GET', '/api/models/' + model)).body.portable;
    assert.deepEqual(graph.lanes.flatMap((l) => l.ops).find((o) => o.id === id).parameterLinks, [link]);
    const removal = await h.call(
      'DELETE',
      '/api/lanes' + at + '/steps/' + step.id + '?model=' + model + '&revision=' + linked.body.lane.revision,
    );
    assert.equal(removal.status, 400, JSON.stringify(removal.body));
    assert.match(removal.body.error.message, /liaison/);
    const unlinked = await edit(linked.body.lane.revision, null);
    assert.equal(unlinked.body.lane.steps[0].parameterLinks, undefined);
  }
});

test('Wet/Dry sur un couloir large : réglage en place, refus et rappel', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.sourceWithStages({ firstChannel: 1, width: 4 });
  const lane = (await h.call('GET', '/api/lanes')).body.find((l) => l.kind === 'source');
  assert.ok(lane.library.some((o) => o.mode === 'wetDry'));
  const path = '/api/lanes/' + lane.id + '/steps';
  const after = lane.steps.find((s) => s.stage === 'eq').id;
  const insert = (pointB) =>
    h.call('POST', path, { type: 'selector', mode: 'wetDry', after, pointB, revision: lane.revision });
  assert.equal((await insert(after)).status, 400);
  const added = await insert('entry');
  assert.equal(added.status, 200, JSON.stringify(added.body));
  const step = added.body.lane.steps.find((s) => s.wetPct === 100);
  const patch = (settings) => h.call('PATCH', path + '/' + step.id, { revision: added.body.lane.revision, settings });
  for (const settings of [{ wetPct: -1 }, { wetPct: 101 }, { selectedB: true }, { wetPct: 50, selectedB: true }])
    assert.equal((await patch(settings)).status, 400);
  const changed = await patch({ wetPct: 25 });
  assert.equal(changed.status, 200, JSON.stringify(changed.body));
  assert.match(h.langs.at(-1).commands().at(-1), /~mxLaneSet.*leftGain: 0.25.*rightGain: 0.75/);
  await h.engine.restart();
  assert.equal((await h.call('GET', '/api/lanes/' + lane.id)).body.steps.find((s) => s.id === step.id).wetPct, 25);
});
