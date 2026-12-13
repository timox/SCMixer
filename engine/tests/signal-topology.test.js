import test from 'node:test';
import assert from 'node:assert/strict';
import { processingActive, projectTopology } from '../src/contract/signal-topology.js';

import { spectralRise } from '../src/runtime/stage-spectrum.js';
import { readFileSync } from 'node:fs';
import { exampleTopology } from '../tools/example-topology.mjs';

test('la topologie d’exemple des tests Qt est celle que projette le moteur (node tools/export-fixtures.mjs)', () => {
  const file = new URL('../../desktop/tests/fixtures/engine-topology.json', import.meta.url);
  assert.deepEqual(JSON.parse(readFileSync(file, 'utf8')), exampleTopology());
});

test('sonde : silence, gain uniforme et apparition d’une fréquence sous le plancher d’entrée', () => {
  assert.equal(spectralRise([-120, -120], [-120, -120], 100), null);
  assert.equal(spectralRise([-120, -42, -37, -20, -120], [-120, -36, -31, -14, -120], 100), null);
  assert.deepEqual(spectralRise([-120, -120, -120], [-120, -46, -120], 100), {
    hz: 200,
    beforeDb: -120,
    afterDb: -46,
    deltaDb: null,
  });
});

test('traitement engagé : chemin direct, enveloppes de variantes et valeur non confirmée', () => {
  for (const [stage, def, controls, active] of [
    ['eq', 'mx_eqdirect_2', {}, false],
    ['eq', 'mx_eq_8', { bypass: 0 }, true],
    ['eq', 'mx_eq_8', { bypass: 1 }, false],
    ['eq', 'mx_eq_8', {}, undefined],
    ['hp', 'mx_variant_a', { enabled: 0 }, false],
    ['lp', 'mx_variant_b', { enabled: 1 }, true],
    ['lp', 'inconnu', { enabled: 'c12' }, undefined],
    ['pitch', 'mx_pitch_1', { blend: -1 }, false],
    ['pitch', 'mx_pitch_8', { blend: 0 }, true],
    ['mix', 'mx_mix_2', { mute: 1 }, false],
    ['mix', 'mx_mix_2', { mute: 0, volume: 0 }, true],
    ['dyn', 'mx_dyn_2', { lowBypass: 1, midBypass: 1, highBypass: 1 }, false],
    ['dyn', 'mx_dyn_2', { lowBypass: 1, midBypass: 0 }, true],
    ['dyn', 'mx_dyn_2', {}, undefined],
    ['compressor', 'mx_output_variant_a', { compressorBypass: 1 }, false],
    ['limiter', 'mx_output_variant_b', { limiterEnabled: 1 }, true],
    ['writer', 'mx_output_writer', {}, undefined],
    ['input', 'mx_in_2', {}, true],
  ])
    assert.equal(processingActive(stage, def, controls), active, stage);
  for (const stage of ['vst', 'vstReturn']) {
    const active = (status, bypass) => processingActive(stage, null, {}, { status }, bypass);
    assert.equal(active('active', 0), true);
    assert.equal(active('active', 1), false);
    assert.equal(active('failed', 0), false);
    assert.equal(active('active', undefined), undefined);
    assert.equal(active('unresponsive', 0), undefined);
  }
});

test('ordre physique, remplacement, somme et recouvrement mono/stéréo sans indices graphiques', () => {
  const tree = {
    rootId: 0,
    nodes: ['a', 'b', 'c', 'd', 'e'].map((synthDef, order) => ({
      nodeId: 100 + order,
      parentId: 0,
      order,
      kind: 'synth',
      synthDef,
      controls: { input: 7 },
    })),
  };
  const port = (direction, address, width, type) => ({ direction, address, width, type });
  const defs = new Map([
    ['a', [port('writes', 6, 2, 'Out')]],
    ['b', [port('writes', 6, 2, 'ReplaceOut')]],
    ['c', [port('writes', 7, 1, 'Out')]],
    ['d', [port('reads', 'input', 1, 'In')]],
    ['e', [port('reads', 'unresolved', 1, 'In')]],
  ]);
  const result = projectTopology(tree, defs, new Map(), 8);
  assert.deepEqual(
    result.buses.map((b) => [b.first, b.width, b.hardwareOutput]),
    [
      [6, 1, true],
      [7, 1, true],
    ],
  );
  assert.deepEqual(
    result.edges.map((e) => e.from),
    [result.nodes[1].id, result.nodes[2].id],
  );
  assert.equal(result.orphans[0].reason, 'unresolved-port');
  const restarted = { ...tree, nodes: tree.nodes.map((n) => ({ ...n, nodeId: n.nodeId + 400 })) };
  assert.deepEqual(projectTopology(restarted, defs, new Map(), 8).edges, result.edges);
});
import { writeFileSync } from 'node:fs';
import { startHarness } from './helpers/api-harness.js';

test('graphe : cibles, aperçu sans mutation, application, conflit et annulation', async (t) => {
  const stages = ['input', 'smoothing', 'inputCompressor', 'eq'];
  let sourceId;
  const h = await startHarness({
    lang: {
      reply(code) {
        if (code.includes("'/g_queryTree'")) {
          const order = h.engine.session().lanes.find((l) => l.sourceId === sourceId)?.steps ?? [];
          const ids = order.map((s) => stages.indexOf(s.stage)).filter((i) => i >= 0);
          return JSON.stringify([0, 0, ids.length, ...ids.flatMap((i) => [100 + i, -1, 'test_move'])]);
        }
        const file = /File\.use\("(.*?)", "w"/.exec(code)?.[1];
        if (file) {
          writeFileSync(
            file,
            JSON.stringify([[['test_move', []]], [], stages.map((s, i) => [100 + i, 'source', sourceId, s, ''])]),
          );
          return 'ok';
        }
      },
    },
  });
  t.after(() => h.close());
  // Étages fixes présents : le test déplace le lissage, le compresseur d'entrée et l'égaliseur.
  await h.sourceWithStages({ firstChannel: 1, width: 2 });
  sourceId = h.engine.session().sources[0].id;
  const topology = (await h.call('GET', '/api/signal-topology')).body;
  const base = { revision: topology.revision, block: topology.nodes[1].id };
  const call = (op, body) => h.call('POST', '/api/signal-topology/moves/' + op, body);
  const targets = await call('targets', base);
  assert.equal(targets.status, 200);
  const move = { ...base, target: targets.body.targets.find((row) => row.anchor === topology.nodes[3].id) };
  const before = h.engine.session();
  const preview = await call('preview', move);
  assert.equal(preview.status, 200);
  assert.equal(preview.body.order.at(-1), base.block);
  assert.deepEqual(h.engine.session(), before);
  const applied = await call('apply', move);
  assert.equal(applied.status, 200);
  assert.deepEqual(
    applied.body.topology.nodes.map((n) => n.id),
    preview.body.order,
  );
  assert.equal((await call('apply', move)).status, 409);
  const undone = await call('apply', { ...applied.body.inverse, revision: applied.body.topology.revision });
  assert.equal(undone.status, 200);
  assert.deepEqual(undone.body.topology.nodes, topology.nodes);
});

test('route de topologie : relevé cohérent, lecture sans mutation, arbre changeant écarté', async (t) => {
  let stale = false,
    reads = 0;
  let attached;
  const attachedFile = new Promise((resolve) => {
    attached = resolve;
  });
  const h = await startHarness({
    lang: {
      reply(code) {
        if (code.includes("'/g_queryTree'")) {
          reads++;
          return JSON.stringify([0, 0, 1, stale && reads % 2 === 0 ? 105 : 104, -1, 'test_routes']);
        }
        if (code.includes('stage-spectrum.scd')) {
          const [, file, done] = /8192, "(.*?)", "(.*?)"\)/.exec(code);
          const dry = Array(4095).fill(-80),
            wet = dry.slice();
          dry[199] = -36;
          wet[199] = -24;
          writeFileSync(file, JSON.stringify([40960, dry, wet]));
          attached(done);
          return 'started';
        }
        const filename = /File\.use\("(.*?)", "w"/.exec(code)?.[1];
        if (filename) {
          writeFileSync(
            filename,
            JSON.stringify([
              [
                [
                  'test_routes',
                  [
                    ['reads', 'bus', 2, 'In'],
                    ['writes', 0, 2, 'Out'],
                  ],
                ],
              ],
              [
                [
                  104,
                  [
                    ['bus', 16],
                    ['bypass', 1],
                  ],
                ],
              ],
              [[104, 'source', 'id', 'vstReturn', 'instance']],
            ]),
          );
          return 'ok';
        }
      },
    },
  });
  t.after(() => h.close());
  const before = h.engine.session();
  const first = await h.call('GET', '/api/signal-topology');
  assert.equal(first.status, 200);
  assert.equal(first.body.status, 'running');
  assert.equal(first.body.nodes[0].reads[0].first, 16);
  assert.equal(first.body.nodes[0].hints.kind, 'selector');
  assert.equal(first.body.nodes[0].hints.processingActive, false);
  assert.deepEqual(first.body.nodes[0].hints.settingsLink, {
    scope: 'insert',
    target: 'id',
    stage: 'vstReturn',
    instanceId: 'instance',
  });
  assert.equal(first.body.buses[0].hardwareOutput, true);
  const second = await h.call('GET', '/api/signal-topology');
  assert.equal(second.body.revision, first.body.revision);
  const target = { revision: first.body.revision, id: first.body.nodes[0].id, nodeId: 104, input: 17, output: 1 };
  const measure = (selection) => h.call('POST', '/api/signal-topology/spectrum', selection);
  const pending = measure(target);
  const done = await attachedFile;
  try {
    assert.equal((await measure(target)).status, 409);
    await assert.rejects(
      h.engine.mutate(() => {
        throw new Error('mutation disponible');
      }),
      /mutation disponible/,
    );
  } finally {
    writeFileSync(done, 'ok');
  }
  const spectrum = await pending;
  assert.equal(spectrum.status, 200);
  assert.deepEqual(spectrum.body.rise, { hz: 1000, beforeDb: -36, afterDb: -24, deltaDb: 12 });
  assert.equal((await measure({ ...target, nodeId: 999 })).status, 409);
  assert.equal((await measure({ ...target, input: 88 })).status, 400);
  assert.equal((await measure({ ...target, output: '1' })).status, 400);
  stale = true;
  const changed = await h.call('GET', '/api/signal-topology');
  assert.equal(changed.body.status, 'stale');
  assert.deepEqual(changed.body.nodes, []);
  assert.deepEqual(h.engine.session(), before);
});
test('graphe sans indice : groupes vides, dérivations, sommes sans lecteur et retour temporel', () => {
  const group = { kind: 'group', nodeId: 1, parentId: 0, order: 0 };
  const synth = (nodeId, reads, writes) => ({
    kind: 'synth',
    nodeId,
    parentId: 1,
    order: nodeId,
    synthDef: 'arbitrary',
    controls: { reads, writes },
  });
  const tree = {
    rootId: 0,
    nodes: [
      group,
      synth(2, 20, 30),
      synth(3, 30, 40),
      synth(4, 30, 50),
      synth(5, 40, 20),
      synth(6, 50, 20),
      { ...group, nodeId: 7, order: 7 },
    ],
  };
  const defs = new Map([
    [
      'arbitrary',
      [
        { direction: 'reads', address: 'reads', width: 1, type: 'InFeedback' },
        { direction: 'writes', address: 'writes', width: 1, type: 'Out' },
      ],
    ],
  ]);
  const result = projectTopology(tree, defs, new Map(), 8);
  assert.deepEqual(result.groups.at(-1).children, []);
  assert.equal(result.buses.find((b) => b.first === 30).readers.length, 2);
  assert.equal(result.buses.find((b) => b.first === 20).writers.length, 2);
  assert.equal(result.edges.filter((e) => e.feedback).length, 2);
  tree.nodes.push(synth(8, 20, 999));
  assert.deepEqual(projectTopology(tree, defs, new Map(), 8).buses.at(-1).readers, []);
});
