function busAddress(expression, controls, hardwareOutputs) {
  if (typeof expression === 'number') return expression;
  if (typeof expression === 'string') return controls?.[expression];
  if (!Array.isArray(expression)) return NaN;
  const [operator, a, b] = expression;
  if (operator === 'hardwareOutputs') return hardwareOutputs;
  const left = busAddress(a, controls, hardwareOutputs), right = busAddress(b, controls, hardwareOutputs);
  if (!Number.isFinite(left) || !Number.isFinite(right)) return NaN;
  switch (operator) {
    case '+': return left + right;
    case '-': return left - right;
    case '*': return left * right;
    default: return NaN;
  }
}

/** Projection d'un relevé /g_queryTree et des ports audio décrits par SynthDesc.
 * Les identités transmises par l'hôte distinguent les instances logiques après redémarrage.
 * Pour un nœud anonyme, le chemin ordinal reste stable tant que sa fratrie garde son ordre.
 */
export function projectTopology(tree, definitions, identities, hardwareOutputs) {
  const groups = [{id:'root', nodeId:tree.rootId, parent:null, children:[]}];
  const parents = new Map([[tree.rootId, groups[0]]]);
  const nodes = [], orphans = [], accesses = [];
  const siblings = new Map();
  for (const entry of tree.nodes) {
    const parent = parents.get(entry.parentId);
    if (!parent) throw new Error('Parent absent du relevé : ' + entry.parentId);
    const segment = entry.kind === 'group' ? 'group' : 'synth/' + encodeURIComponent(entry.synthDef);
    const path = parent.id + '/' + segment;
    const index = siblings.get(path) ?? 0;
    siblings.set(path, index + 1);
    const identity = identities.get(entry.nodeId);
    const id = identity?.id ?? path + '/' + index;
    const item = {id, nodeId:entry.nodeId, parent:parent.id, order:entry.order};
    if (identity?.hints) item.hints = identity.hints;
    parent.children.push(id);
    if (entry.kind === 'group') {
      item.children = [];
      groups.push(item);
      parents.set(entry.nodeId, item);
      continue;
    }
    const node = {...item, synthDef:entry.synthDef, reads:[], writes:[]};
    nodes.push(node);
    const definition = definitions.get(entry.synthDef);
    if (!definition) {
      orphans.push({node:id, reason:'definition-unavailable'});
      continue;
    }
    for (const {direction, address, width, type} of definition) {
      const first = busAddress(address, entry.controls, hardwareOutputs);
      if (!Number.isSafeInteger(first) || first < 0 || !Number.isSafeInteger(width) || width < 1) {
        orphans.push({node:id, reason:'unresolved-port', direction, type});
        continue;
      }
      const port = {first, width, type};
      node[direction].push(port);
      accesses.push({node:id, order:entry.order, direction, ...port});
    }
  }

  // Deux plages peuvent se recouvrir partiellement (p. ex. lecture mono d'une écriture stéréo).
  const limits = new Set([hardwareOutputs]);
  for (const port of accesses) {
    limits.add(port.first);
    limits.add(port.first + port.width);
  }
  const boundaries = [...limits].sort((a,b) => a-b);
  const buses = [], edges = [];
  for (let i=1; i<boundaries.length; i++) {
    const first = boundaries[i-1], width = boundaries[i] - first;
    const ports = accesses.filter(p => p.first <= first && p.first+p.width >= first+width);
    if (!ports.length) continue;
    const writers = ports.filter(p => p.direction === 'writes');
    const readers = ports.filter(p => p.direction === 'reads');
    const id = 'audio/' + first + '/' + width;
    buses.push({id, first, width, hardwareOutput:first < hardwareOutputs,
      writers:[...new Set(writers.map(p => p.node))], readers:[...new Set(readers.map(p => p.node))]});
    for (const reader of new Map(readers.map(p => [p.node,p])).values()) {
      let preceding = writers.filter(w => w.order < reader.order);
      const replace = preceding.findLastIndex(w => w.type === 'ReplaceOut');
      if (replace >= 0) preceding = preceding.slice(replace);
      const sources = preceding.length ? preceding : writers.filter(w => w.order > reader.order);
      for (const writer of new Map(sources.map(p => [p.node,p])).values())
        edges.push({from:writer.node, to:reader.node, bus:id, feedback:writer.order > reader.order});
    }
  }
  return {groups, nodes, buses, edges, orphans};
}
