/**
 * Topologie du signal d'exemple, produite par la projection réelle du moteur (projectTopology) : deux sources,
 * Master et Cue. Exportée vers desktop/tests/fixtures/engine-topology.json par export-fixtures.mjs ; le test
 * moteur signal-topology.test.js vérifie que ce fichier est à jour, et tst_graphlayout que l'interface trouve
 * tous les champs qu'elle lit. Un champ renommé fait ainsi échouer un test d'un côté ou de l'autre.
 */
import { projectTopology } from '../src/contract/signal-topology.js';

export function exampleTopology() {
  let nextId = 100;
  const nodes = [];
  const group = (parentId, order) => {
    const node = { nodeId: nextId++, parentId, order, kind: 'group' };
    nodes.push(node);
    return node.nodeId;
  };
  const synth = (parentId, order, synthDef) =>
    nodes.push({ nodeId: nextId++, parentId, order, kind: 'synth', synthDef, controls: {} });
  const sources = group(0, 0);
  ['a', 'b'].forEach((name, i) => {
    const source = group(sources, i);
    for (const [order, stage] of ['in', 'eq', 'mix'].entries()) synth(source, order, `mx_${stage}_${name}`);
  });
  const outputs = group(0, 1);
  for (const [order, def] of ['mx_output_base', 'mx_output_writer', 'mx_output_cue'].entries())
    synth(outputs, order, def);
  const port = (direction, address, width, type) => ({ direction, address, width, type });
  const definitions = new Map([
    ['mx_in_a', [port('writes', 20, 2, 'Out')]],
    ['mx_eq_a', [port('reads', 20, 2, 'In'), port('writes', 20, 2, 'ReplaceOut')]],
    ['mx_mix_a', [port('reads', 20, 2, 'In'), port('writes', 16, 2, 'Out'), port('writes', 18, 2, 'Out')]],
    ['mx_in_b', [port('writes', 22, 1, 'Out')]],
    ['mx_eq_b', [port('reads', 22, 1, 'In'), port('writes', 22, 1, 'ReplaceOut')]],
    ['mx_mix_b', [port('reads', 22, 1, 'In'), port('writes', 16, 2, 'Out'), port('writes', 18, 2, 'Out')]],
    ['mx_output_base', [port('reads', 16, 2, 'In'), port('writes', 16, 2, 'ReplaceOut')]],
    ['mx_output_writer', [port('reads', 16, 2, 'In'), port('writes', 0, 2, 'Out')]],
    ['mx_output_cue', [port('reads', 18, 2, 'In'), port('writes', 2, 2, 'Out')]],
  ]);
  const model = projectTopology({ rootId: 0, nodes }, definitions, new Map(), 4);
  return { status: 'running', moveSupported: true, revision: 'exemple', capturedAt: null, ...model };
}
