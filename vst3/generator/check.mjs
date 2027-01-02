// Run from the pinned SCMixer checkout. Never execute code from a model.
import { readFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';
import { resolve } from 'node:path';
import assert from 'node:assert/strict';
const load = (name) => import(pathToFileURL(resolve('engine/src/session', name + '.js')));
const { HostContent } = await load('host-model');
const { portableModel } = await load('portable');
const { graphCatalog, portableSynthDefScript } = await load('portable-graph');
const { graphWithValues } = await load('portable-values');
const { validatePortableLayout, LayoutSave } = await load('portable-layout');
const data = JSON.parse(readFileSync(process.argv[2], 'utf8'));
assert.equal(data.format, 'scmixer.mixer.v3');
assert.equal(data.deliveryTarget, 'vst3');
assert.equal(data.modelName, process.argv[3]);
// Historical releases pin revisions that predate circuit-model.js.
const circuit = data.hostContent?.lanes?.some(lane => lane.kind === 'entry');
const contract = circuit
  ? (await load('circuit-model')).CircuitContent : HostContent;
const content = contract.parse(data.hostContent);
assert.equal(content.deliveryTarget, 'vst3');
const { graph } = portableModel({ content });
const draft = LayoutSave.parse({
  revision: data.model.revision,
  layoutRevision: data.model.layoutRevision,
  layout: data.layout,
  icon: data.icon ?? '',
});
const interfaceManifest = circuit ? (await load('circuit-interface')).hostParameterManifest(content, graph, undefined, draft.layout) : undefined;
validatePortableLayout(graph, graphCatalog(graph), draft, interfaceManifest);
const values = draft.layout.interface?.values;
if (circuit) assert.equal(Object.keys(values ?? {}).length, 0, 'Studio cannot override circuit DSP values');
assert.deepEqual(data.graph, JSON.parse(JSON.stringify(circuit ? graph : graphWithValues(graph, values))));
// The API and generator resolve the exact same instance references. Reject a
// modified export rather than silently rebuilding a different public interface.
assert.deepEqual(data.hostInterface, interfaceManifest);


if (process.argv[4] === '--faustcollision') {
  // Resolve the trusted definitions using the SAME function as portable-sc.mjs.
  // The graph only holds an id and digest; library dependencies are in the descriptor.
  let native = 0;
  let libraries = false;
  portableSynthDefScript(graph.defs, resolve('.'), undefined, [], (_index, effect) => {
    native++;
    libraries ||= (effect.descriptor.libraries ?? []).length !== 0;
  });
  console.log(String(native !== graph.defs.length || libraries));
}
