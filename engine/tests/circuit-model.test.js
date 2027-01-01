import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { PresetStore } from '../src/session/preset-store.js';
import { CircuitContent, newCircuit } from '../src/session/circuit-model.js';
import { assignInputs } from '../src/session/source-inputs.js';
import { graphCatalog, portableGraph, portableSynthDefScript } from '../src/session/portable-graph.js';
import { hostModel, insertHostEffect } from '../src/session/host-model.js';
import catalog from '../src/contract/sc-dsp.json' with { type: 'json' };
import { library } from '../src/session/lane-steps.js';

const variantId = (id) => 'variant-' + catalog.effects.find((e) => e.id === id).uuid;

const route = (laneId) => ({
  kind: 'lane',
  laneId,
  levelDb: 0,
  mute: false,
  channelMap: [
    { from: 1, to: 1 },
    { from: 2, to: 2 },
  ],
});

test('nouveau Standalone : ports de la source choisie, sorties sans traitement ni synthèse implicite', () => {
  const source = assignInputs({ id: 'src-1', name: 'Source six voies' }, [
    { first: 9, width: 2 },
    { first: 13, width: 2 },
    { first: 21, width: 2 },
  ]);
  const ports = [
    { firstChannel: 3, width: 2 },
    { firstChannel: 11, width: 2 },
    { firstChannel: 19, width: 2 },
  ];
  const circuit = newCircuit('standalone', source, ports);
  assert.deepEqual(
    circuit.lanes.map((l) => l.steps),
    [[], [], [], []],
  );
  assert.deepEqual(
    circuit.lanes.map((l) => library(circuit.lanes, l)),
    [[], [], [], []],
  );
  const graph = portableGraph(circuit);
  assert.equal(graph.problems, undefined);
  assert.deepEqual(graph.defs, []);
  assert.deepEqual(graph.lanes[0].inputs, [9, 10, 13, 14, 21, 22]);
  assert.deepEqual(
    graph.lanes[0].ops.map((op) => op.kind),
    ['input'],
  );
  assert.deepEqual(
    graph.lanes.slice(1).map((l) => l.ops),
    [[], [], []],
  );
  assert.deepEqual(
    graph.lanes.slice(1).map((l) => l.destinations[0].physical),
    [3, 11, 19],
  );
  assert.deepEqual(graph.lanes[0].destinations[2].channelMap, [
    { from: 5, to: 1 },
    { from: 6, to: 2 },
  ]);
  assert.equal(portableGraph(newCircuit('standalone', source, ports.slice(0, 1))).problems.length, 1);
  assert.throws(() => newCircuit('standalone', source, [ports[0], ports[0]]));
});

test('nouveau VST3 : deux ports stéréo, dix transits, variantes et copie/somme existantes', (t) => {
  const circuit = newCircuit('vst3');
  const [entry, exit] = circuit.lanes;
  const transits = Array.from({ length: 10 }, (_, i) => ({
    kind: 'bus',
    id: 'transit-' + i,
    name: 'Transit ' + i,
    revision: 1,
    width: 2,
    steps: [],
    destinations: [route(i === 9 ? exit.id : 'transit-' + (i + 1))],
  }));
  entry.destinations = [route(transits[0].id)];
  circuit.lanes.push(...transits.reverse());
  transits.reverse();
  insertHostEffect(circuit, transits[0], variantId('scmixer.expand'), 2);
  insertHostEffect(circuit, transits[1], { id: variantId('scmixer.compress'), parallel: true }, 2);
  const low = insertHostEffect(
    circuit,
    transits[2],
    {
      id: 'faust.lowend',
      modulation: [{ source: 'lfo', parameter: 'threshold', rateHz: 2, depth: 2 }],
    },
    2,
  );
  low.values.mix = 35;
  const model = CircuitContent.parse(circuit);
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'scmixer-circuit-'));
  t.after(() => fs.rmSync(directory, { recursive: true, force: true }));
  const store = new PresetStore(directory);
  const saved = store.createCircuit('Dix transits', model);
  const restored = new PresetStore(directory).get(saved.id);
  assert.deepEqual(restored.content, model);
  assert.deepEqual(portableGraph(restored.content), portableGraph(model));
  const graph = portableGraph(model);
  assert.equal(graph.problems, undefined);
  assert.deepEqual(graph.host, {
    input: { lane: entry.id, width: 2 },
    output: { lane: exit.id, width: 2 },
    sidechain: { lane: entry.id, width: 2 },
  });
  const [key] = graph.lanes.find((l) => l.id === entry.id).ops;
  assert.equal(key.kind, 'sidechain');
  assert.deepEqual(key.sheet, { scope: 'synthdef', stage: 'mx_audition_key' });
  assert.equal(key.bypass, false);
  assert.deepEqual(
    graphCatalog(graph)
      .find((f) => f.id === 'sidechain')
      .params.map((p) => [p.key, p.brick]),
    [['sidechain.active', 'switch']],
  );
  assert.deepEqual(graph.order, [entry.id, ...transits.map((l) => l.id), exit.id]);
  assert.equal(graph.lanes.length, 12);
  assert.equal(graph.defs.length, 3);
  assert.equal(graph.lanes.find((l) => l.id === transits[1].id).bands.length, 2);
  assert.ok(graph.lanes.find((l) => l.id === transits[2].id).ops.some((op) => op.args.mix === 35));
  assert.deepEqual(graph.lanes.find((l) => l.id === exit.id).ops, []);
  assert.throws(() => insertHostEffect(circuit, exit, variantId('scmixer.compress'), 2));
  transits[9].destinations = [route(transits[0].id)];
  assert.equal(CircuitContent.safeParse(circuit).success, false);
  transits[9].destinations = [];
  assert.equal(CircuitContent.safeParse(circuit).success, true);
  assert.ok(portableGraph(circuit).problems);
  const draft = store.createCircuit('Déconnecté', circuit);
  assert.deepEqual(new PresetStore(directory).get(draft.id).content, CircuitContent.parse(circuit));
  assert.deepEqual(store.get(saved.id), saved);
  transits[9].destinations = [route(exit.id)];
  assert.equal(CircuitContent.safeParse(circuit).success, true);
  exit.width = 3;
  assert.equal(CircuitContent.safeParse(circuit).success, false);
  exit.width = 2;
  entry.sourceId = 'physical';
  assert.equal(CircuitContent.safeParse(circuit).success, false);
  delete entry.sourceId;
  // The stereo auxiliary port of the new plan is a host boundary, not a physical
  // source or extra main bus. This test exercises the plan, not the SDK/runtime.
  low.modulation.push({ source: 'envelope', parameter: 'mix', attackMs: 10, releaseMs: 100, depth: 8 });
  const auxiliary = portableGraph(CircuitContent.parse(circuit));
  assert.deepEqual(auxiliary.host.sidechain, { lane: entry.id, width: 2 });
  assert.equal(auxiliary.defs.find((def) => def.faust?.id === low.effect).faust.auxWidth, 2);
  assert.equal(auxiliary.lanes.length, graph.lanes.length);
  assert.ok(auxiliary.lanes.every((lane) => lane.inputs === undefined));
  low.values.mix = 10000;
  assert.equal(CircuitContent.safeParse(circuit).success, false);
});

for (const target of ['standalone', 'vst3'])
  test(`égaliseur inséré dans un circuit ${target} : actif et contournement exportés`, () => {
    const source = assignInputs({ id: 'src-1', name: 'Stéréo' }, [{ first: 1, width: 2 }]);
    const circuit =
      target === 'vst3' ? newCircuit(target) : newCircuit(target, source, [{ firstChannel: 1, width: 2 }]);
    const [entry, exit] = circuit.lanes;
    const transit = {
      kind: 'bus',
      id: 'transit',
      name: 'EQ',
      width: 2,
      revision: 1,
      steps: [],
      destinations: [route(exit.id)],
    };
    circuit.lanes.push(transit);
    entry.destinations = [route(transit.id)];
    const eq = insertHostEffect(circuit, transit, 'output.eq', 2);
    eq.bypass = true;
    const op = () =>
      portableGraph(CircuitContent.parse(circuit))
        .lanes.find((l) => l.id === transit.id)
        .ops.find((o) => o.id === eq.id);
    assert.equal(op().bypass, true);
    assert.equal(op().inserted, true);
    eq.bypass = false;
    assert.equal(!!op().bypass, false);
    assert.equal(op().inserted, true);
  });

test('compresseur du nouveau circuit : clé stéréo figée, contrat historique mono conservé', () => {
  const circuit = newCircuit('vst3');
  const [entry, exit] = circuit.lanes;
  const transit = {
    kind: 'bus',
    id: 'keyed',
    name: 'Compression',
    width: 2,
    revision: 1,
    steps: [],
    destinations: [route(exit.id)],
  };
  circuit.lanes.push(transit);
  entry.destinations = [route(transit.id)];
  insertHostEffect(circuit, transit, 'inputCompressor', 2);
  const graph = portableGraph(CircuitContent.parse(circuit));
  assert.deepEqual(graph.host.sidechain, { lane: entry.id, width: 2 });
  assert.deepEqual(graph.defs, [{ name: 'mx_inputCompressor_2', width: 2, fixed: { sidechainWidth: 2 } }]);
  assert.match(portableSynthDefScript(graph.defs, 'out'), /sidechainWidth: 2/);
  const legacy = portableGraph(hostModel(2, ['inputCompressor']));
  assert.equal(legacy.host.sidechain.width, 1);
  assert.deepEqual(legacy.defs, [{ name: 'mx_inputCompressor_2', width: 2 }]);
  assert.doesNotMatch(portableSynthDefScript(legacy.defs, 'out'), /sidechainWidth/);
  for (const width of [1, 6])
    assert.match(
      portableSynthDefScript([{ ...graph.defs[0], width, name: 'mx_inputCompressor_' + width }], 'out'),
      /sidechainWidth: 2/,
    );
  for (const def of [
    { ...graph.defs[0], fixed: { sidechainWidth: 1 } },
    { ...graph.defs[0], name: 'mx_lpLPF_2' },
    { ...graph.defs[0], width: 1 },
  ])
    assert.throws(() => portableSynthDefScript([def], 'out'));
});

test('Une variable globale VST3 pilote deux traitements et conserve sa valeur à la réouverture', () => {
  const circuit = newCircuit('vst3', undefined, undefined, { withTransit: true });
  const lane = circuit.lanes.find((l) => l.kind === 'bus');
  const macro = insertHostEffect(circuit, lane, variantId('scmixer.macro'), 2);
  macro.variant.values = { macro: 50 };
  for (const depth of [6, -6]) {
    const target = insertHostEffect(circuit, lane, 'faust.lowend', 2);
    target.parameterLinks = [{ sourceStep: macro.id, sourceControl: 'mxVar0', targetControl: 'threshold', depth }];
  }
  const graph = portableGraph(CircuitContent.parse(JSON.parse(JSON.stringify(circuit))));
  const ops = graph.lanes.flatMap((l) => l.ops);
  const control = ops.find((op) => op.id === macro.id);
  assert.equal(control.args.mxVar0, 50);
  assert.equal(control.controls[0].max, 100);
  const links = ops.flatMap((op) => op.parameterLinks ?? []);
  assert.deepEqual(links.map((link) => link.depth).sort(), [-6, 6]);
  assert.ok(links.every((link) => link.sourceStep === macro.id));
});

test('les dépendances entre traitements refusent également les cycles de modulation indirects', () => {
  const circuit = newCircuit('vst3', undefined, undefined, { withTransit: true });
  const lane = circuit.lanes.find((candidate) => candidate.kind === 'bus');
  const a = insertHostEffect(circuit, lane, 'faust.lowend', 2);
  const b = insertHostEffect(circuit, lane, 'faust.lowend', 2);
  b.parameterLinks = [{ sourceStep: a.id, sourceControl: 'threshold', targetControl: 'threshold', depth: 1 }];
  assert.equal(CircuitContent.safeParse(circuit).success, true);
  a.parameterLinks = [{ sourceStep: b.id, sourceControl: 'threshold', targetControl: 'threshold', depth: 1 }];
  const result = CircuitContent.safeParse(circuit);
  assert.equal(result.success, false);
  assert.match(result.error.issues[0].message, /Boucle de liaisons/);
});
