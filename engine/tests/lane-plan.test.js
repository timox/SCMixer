import test from 'node:test';
import assert from 'node:assert/strict';
import {
  emptySession,
  addSource,
  setSourceStage,
  setOutputStage,
  setSourcePresence,
  OPTIONAL_SOURCE_STAGES,
} from '../src/session/session-model.js';
import { reorderLane } from '../src/session/session-lanes.js';
import { planDiff, eqKind, sourceFixedPlan, outputFixedPlan } from '../src/sc/lane-plan.js';
import { addLaneStep, library } from '../src/session/lane-steps.js';
import { defaultSourceProcessing } from '../src/contract/schemas.js';

const source = () => addSource(emptySession(), { name: 'A', firstChannel: 1, width: 2 }).session;
// Source dont les étages fixes sont tous présents (chaîne d'avant le couloir vide), filtres exceptés.
const full = () =>
  OPTIONAL_SOURCE_STAGES.filter((stage) => !['hp', 'lp'].includes(stage)).reduce(
    (s, stage) => setSourcePresence(s, 'src-1', stage, true),
    source(),
  );
const laneOf = (session, id = 'src-1') => session.lanes.find((l) => l.sourceId === id || l.outputId === id);
const plan = (session, id) => {
  const lane = laneOf(session, id);
  return lane.kind === 'source' ? sourceFixedPlan(lane) : outputFixedPlan(lane);
};
const defs = (session, id) => plan(session, id).map((n) => n.def);

test('couloir vide : une source neuve n’a que la lecture, le gain d’entrée et le mix', () => {
  assert.deepEqual(defs(source()), ['in', 'inputGain', 'mix']);
  assert.deepEqual(
    laneOf(source())
      .steps.filter((s) => s.stage !== 'input' && s.stage !== 'mix')
      .map((s) => [s.stage, s.bypass, s.settings.inserted]),
    OPTIONAL_SOURCE_STAGES.map((stage) => [stage, true, false]),
  );
});

test('étages présents : même chaîne que ~mxCreateSource (filtres retirés, EQ neutre en direct)', () => {
  assert.deepEqual(defs(full()), [
    'in',
    'smoothing',
    'inputCompressor',
    'inputGain',
    'eqdirect',
    'pitch',
    'dyn',
    'mix',
  ]);
});

test('EQ : direct seulement si toutes les valeurs sont neutres', () => {
  const eq = defaultSourceProcessing().eq;
  assert.equal(eqKind(eq), 'eqdirect');
  for (const change of [{ low: 0.6 }, { midMul: 0.9 }, { highAdd: 0.1 }, { lowSolo: true }, { band2Enabled: true }])
    assert.equal(eqKind({ ...eq, ...change }), 'eq', JSON.stringify(change));
});

test('filtres insérés à leur place ; contourner l’EQ laisse les deux filtres actifs', () => {
  let s = setSourceStage(full(), 'src-1', 'hp', { inserted: true, enabled: true, model: 'RHPF' }, true);
  s = setSourceStage(s, 'src-1', 'lp', { inserted: true, enabled: true }, true);
  s = setSourceStage(s, 'src-1', 'eq', { bypass: true, low: 0.7 }, true);
  assert.deepEqual(defs(s).slice(4, 7), ['eq', 'hpRHPF', 'lpBLowPass']);
  for (const n of plan(s).slice(5, 7)) assert.equal(n.values.enabled, true);
});

test('ordre déplacé : gain d’entrée avant le premier étage fixe non déplaçable (règle de l’ancien ~mxOrderSource)', () => {
  const s = full();
  const lane = laneOf(s);
  const step = (stage) => lane.steps.find((x) => x.stage === stage);
  const moved = reorderLane(s, lane, step('smoothing'), step('eq').id);
  assert.deepEqual(defs(moved).slice(0, 5), ['in', 'inputCompressor', 'inputGain', 'eqdirect', 'smoothing']);
});

test('sortie : un nœud indépendant par traitement, compresseur et limiteur insérés', () => {
  let s = full();
  const base = ['mx_output_infraHpf', 'mx_output_sideHpf', 'mx_output_eq', 'mx_output_mix', 'mx_output_clipper'];
  assert.deepEqual(defs(s, 'master'), base);
  assert.deepEqual(
    plan(s, 'master').map((n) => n.key),
    ['infraHpf', 'sideHpf', 'eq', 'mix', 'clipper'],
  );
  for (const n of plan(s, 'master'))
    assert.deepEqual(n.values, laneOf(s, 'master').steps.find((step) => step.stage === n.key).settings);
  s = setOutputStage(s, 'master', 'compressor', { inserted: true, model: 'CompanderD' }, true);
  s = setOutputStage(s, 'master', 'limiter', { inserted: true, enabled: true }, true);
  assert.deepEqual(defs(s, 'master'), [...base, 'mx_output_companderD', 'mx_output_limiter']);
});

test('plan fixe : ne matérialise pas les réglages des étapes installées par le programme de couloir', () => {
  const session = structuredClone(full());
  for (const [id, fixedPlan] of [
    ['src-1', sourceFixedPlan],
    ['master', outputFixedPlan],
  ]) {
    const lane = laneOf(session, id);
    const expected = fixedPlan(lane);
    const after = lane.steps[0].id;
    const custom = addLaneStep(session, lane, { type: 'processing', stage: 'bandCompressor', after }, 24000);
    const selector = addLaneStep(session, lane, { type: 'selector', after: custom.id, pointB: 'entry' }, 24000);
    let reads = 0;
    for (const [step, property] of [
      [custom, 'settings'],
      [selector, 'selectedB'],
    ]) {
      const value = step[property];
      Object.defineProperty(step, property, {
        get() {
          reads += 1;
          return value;
        },
      });
    }
    assert.deepEqual(fixedPlan(lane), expected);
    assert.equal(reads, 0, id);
  }
});

test('diff : plan identique → aucune opération', () => {
  const p = plan(full());
  assert.deepEqual(planDiff(p, p), []);
});

test('diff : réglage simple → un seul « set » avec les champs modifiés', () => {
  const s = full();
  const next = setSourceStage(s, 'src-1', 'pitch', { blend: 0.2 }, true);
  const ops = planDiff(plan(s), plan(next));
  assert.equal(ops.length, 1);
  assert.equal(ops[0].op, 'set');
  assert.deepEqual(Object.keys(ops[0].values), ['blend']);
});

test('diff : changement de SynthDef ou d’argument fixé → remplacement à la même place', () => {
  const s = full();
  const eq = planDiff(plan(s), plan(setSourceStage(s, 'src-1', 'eq', { low: 0.7 }, true)));
  assert.deepEqual(
    eq.map((o) => [o.op, o.def]),
    [['replace', 'eq']],
  );
  const pitch = planDiff(plan(s), plan(setSourceStage(s, 'src-1', 'pitch', { windowSize: 0.1 }, true)));
  assert.deepEqual(
    pitch.map((o) => o.op),
    ['replace'],
  );
});

test('diff : insertion et retrait d’un filtre', () => {
  const s = full();
  const inserted = setSourceStage(s, 'src-1', 'hp', { inserted: true }, true);
  const add = planDiff(plan(s), plan(inserted));
  assert.equal(add.length, 1);
  assert.equal(add[0].op, 'create');
  assert.equal(add[0].after, laneOf(s).steps.find((x) => x.stage === 'eq').id);
  assert.deepEqual(planDiff(plan(inserted), plan(s)), [
    { op: 'free', id: laneOf(s).steps.find((x) => x.stage === 'hp').id },
  ]);
});

test('diff : réordonner ne déplace que le nœud concerné, sans le recréer', () => {
  const s = full();
  const lane = laneOf(s);
  const step = (stage) => lane.steps.find((x) => x.stage === stage);
  const moved = reorderLane(s, lane, step('smoothing'), step('eq').id);
  const ops = planDiff(plan(s), plan(moved));
  assert.ok(ops.every((o) => o.op === 'move'));
  // Appliquer les déplacements donne l'ordre cible.
  const order = plan(s).map((n) => n.id);
  for (const o of ops) {
    order.splice(order.indexOf(o.id), 1);
    order.splice(o.after === null ? 0 : order.indexOf(o.after) + 1, 0, o.id);
  }
  assert.deepEqual(
    order,
    plan(moved).map((n) => n.id),
  );
});

test('diff : appliquer les opérations à une liste reproduit toujours le plan cible', () => {
  const ids = (n) => Array.from({ length: n }, (_, i) => ({ id: 'n' + i, def: 'd', values: {}, fixed: {} }));
  const shuffles = [
    [3, 0, 1, 2],
    [2, 1, 0, 3],
    [0, 4, 2, 1],
    [5, 1, 3],
  ];
  for (const order of shuffles) {
    const before = ids(5);
    const after = order.map((i) => ({ id: 'n' + i, def: 'd', values: {}, fixed: {} }));
    const list = before.map((n) => n.id);
    for (const o of planDiff(before, after)) {
      if (o.op === 'free' || o.op === 'move') list.splice(list.indexOf(o.id), 1);
      if (o.op === 'move' || o.op === 'create') list.splice(o.after === null ? 0 : list.indexOf(o.after) + 1, 0, o.id);
    }
    assert.deepEqual(
      list,
      after.map((n) => n.id),
      JSON.stringify(order),
    );
  }
});

test('sortie : chaque frontiere de traitement est une insertion, avant et apres volume', () => {
  const session = full();
  const lane = laneOf(session, 'master');
  const offer = library(session.lanes, lane).find((entry) => entry.type === 'splitter');
  assert.deepEqual(offer.after, [
    null,
    ...lane.steps.filter((step) => step.settings?.inserted !== false).map((step) => step.id),
  ]);
});
