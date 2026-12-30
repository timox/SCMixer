import test from 'node:test';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { addLaneStep, editCustomStep } from '../src/session/lane-steps.js';
import { graphCatalog, portableGraph } from '../src/session/portable-graph.js';
import path from 'node:path';
import { newCircuit } from '../src/session/circuit-model.js';
import { insertHostEffect } from '../src/session/host-model.js';
import { auditionPlan, changeCode, startCode } from '../src/sc/circuit-audition.js';
import { startHarness } from './helpers/api-harness.js';

const files = { host: path.resolve('basse.wav'), key: path.resolve('kick.wav'), channels: 0 };
const circuit = () => newCircuit('vst3', undefined, undefined, { withTransit: true });

test('Écoute VST3 locale, deux fichiers indépendants et aucun changement de session', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const content = circuit();
  insertHostEffect(content, content.lanes[2], 'inputCompressor', 2);
  const { id } = h.presets.insert('Test', content);
  const client = randomUUID();
  const post = (action, params = {}) =>
    h.call('POST', '/api/models/' + id + '/audition', { action, client, ...params });
  const session = structuredClone(h.engine.session());
  assert.equal((await post('start', { ...files, host: 'relative.wav' })).status, 400);
  const reply = await post('start', files);
  assert.equal(reply.status, 204, JSON.stringify(reply));
  const command = h.langs.at(-1).commands().at(-1);
  assert.match(command, /~mxAuditionStart/);
  assert.ok(command.includes('basse.wav') && command.includes('kick.wav'));
  assert.equal((await post('stop', { client: randomUUID() })).status, 409);
  assert.equal((await post('key', { connected: false })).status, 204);
  assert.ok(h.langs.at(-1).commands().at(-1).includes('~mxAuditionKey.(0)'));
  assert.equal((await post('stop')).status, 204);
  assert.match(h.langs.at(-1).commands().at(-1), /~mxAuditionStop/);
  assert.deepEqual(h.engine.session(), session);
});

test('Les réglages Faust changent en place et un nouveau routage demande une relance', () => {
  const content = circuit();
  const step = insertHostEffect(content, content.lanes[2], 'faust.lowend', 2);
  const initial = auditionPlan(content);
  assert.ok(startCode(initial, files).includes('kick.wav'));
  step.values.threshold = -36;
  const next = auditionPlan(content);
  assert.match(changeCode(initial, next), /~mxAuditionSet.*threshold,-36/);
  assert.equal(changeCode(next, next), '');
  insertHostEffect(content, content.lanes[2], 'inputCompressor', 2);
  assert.throws(() => changeCode(next, auditionPlan(content)), /Relancez/);
});

test('Wet/Dry : un seul prélèvement avant Faust et sidechain, dosage partagé avec le graphe exporté', () => {
  const content = circuit();
  const lane = content.lanes[2];
  const first = insertHostEffect(content, lane, 'faust.lowend', 2);
  const last = insertHostEffect(content, lane, 'inputCompressor', 2, first.id);
  const mix = addLaneStep(content, lane, { type: 'selector', mode: 'wetDry', after: last.id, pointB: 'entry' }, 24000);
  const ops = () => portableGraph(content).lanes.find((l) => l.id === lane.id).ops;
  const [tap, a, b, sum] = ops();
  assert.deepEqual([tap.kind, a.id, b.id, sum.kind], ['laneTap', first.id, last.id, 'laneSum']);
  assert.equal(tap.left, sum.right);
  assert.equal(sum.left, sum.bus);
  assert.deepEqual(sum.args, { wetPct: 100 });
  const family = graphCatalog(portableGraph(content)).find((f) => f.id === 'wetDry');
  assert.deepEqual(
    family.params.map((p) => [p.key, p.brick]),
    [
      ['wetDry.active', 'switch'],
      ['wetDry.wetPct', 'knob'],
    ],
  );
  assert.equal(sum.sheet.stage, 'mx_laneSum_{width}');
  let previous = auditionPlan(content);
  for (const pct of [0, 25, 50, 100]) {
    editCustomStep(mix, { settings: { wetPct: pct } });
    assert.equal(ops().at(-1).args.wetPct, pct);
    const next = auditionPlan(content);
    const [[, leftGain, , rightGain]] = next.settings.find(([args]) => args[0] === '\\leftGain');
    assert.equal(Number(leftGain) * -2 + Number(rightGain) * 2, 2 - (4 * pct) / 100);
    assert.equal((Number(leftGain) + Number(rightGain)) * 4, 4);
    assert.match(changeCode(previous, next), /~mxAuditionSet.*leftGain.*rightGain/);
    previous = next;
  }
  editCustomStep(mix, { settings: { wetPct: 25 } });
  editCustomStep(mix, { bypass: true });
  assert.equal(ops().at(-1).bypass, true);
  assert.equal(ops().at(-1).args.wetPct, 25);
  editCustomStep(mix, { bypass: false });
  assert.equal(ops().at(-1).bypass, false);
  assert.equal(ops().at(-1).args.wetPct, 25);
});

test('Wet/Dry : modifier les deux points, remplacer les effets et rouvrir le circuit', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const content = circuit();
  const lane = content.lanes[2];
  const a = insertHostEffect(content, lane, 'faust.lowend', 2);
  const b = insertHostEffect(content, lane, 'inputCompressor', 2, a.id);
  const mix = addLaneStep(content, lane, { type: 'selector', mode: 'wetDry', pointB: 'entry', after: b.id }, 24000);
  editCustomStep(mix, { settings: { wetPct: 37 } });
  const { id } = h.presets.insert('Points', content);
  const url = '/api/lanes/' + lane.id;
  const read = async () => (await h.call('GET', url + '?model=' + id)).body;
  const change = async (step, body, status = 200, replace = false) => {
    const revision = (await read()).revision;
    const result = await h.call(
      replace ? 'POST' : 'PATCH',
      url + '/steps/' + step + (replace ? '/replace' : '') + '?model=' + id,
      { revision, ...body },
    );
    assert.equal(result.status, status, JSON.stringify(result.body.error));
  };
  await change(mix.id, { pointB: b.id }, 400);
  await change(mix.id, { pointB: 'unknown' }, 400);
  await change(a.id, { pointB: 'entry' }, 400);
  await change(mix.id, { after: a.id });
  assert.equal((await read()).steps[1].id, mix.id);
  await change(mix.id, { after: b.id });
  await change(mix.id, { pointB: a.id });
  await change(mix.id, { after: a.id }, 400);
  await change(a.id, { type: 'effect', selection: 'faust.lowendboostextended' }, 200, true);
  await change(b.id, { type: 'effect', selection: 'faust.lowend' }, 200, true);
  const [first, second, restored] = (await read()).steps;
  assert.notEqual(first.id, a.id);
  assert.notEqual(second.id, b.id);
  assert.equal(restored.pointB, first.id);
  assert.equal(restored.wetPct, 37);
  assert.equal(restored.id, mix.id);
  const ops = portableGraph(h.presets.get(id).content).lanes.find((l) => l.id === lane.id).ops;
  assert.deepEqual(
    ops.map((o) => o.kind),
    ['faust', 'laneTap', 'faust', 'laneSum'],
  );
});
