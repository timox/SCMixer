import test from 'node:test';
import assert from 'node:assert/strict';
import { startHarness } from './helpers/api-harness.js';
import { morsureSwagger } from './helpers/morsure-swagger.js';

test('Morsure : composition Faust réelle par Swagger, contrat de contrôle et export VST3 historiques', async (t) => {
  const h = await startHarness({ running: false });
  t.after(() => h.close());
  const { compose, primitives, original, definition, published, inserted, plan, invoke } = await morsureSwagger(
    h.base,
    (line) => t.diagnostic(line),
  );
  assert.equal(definition.nature, 'composite');
  assert.notEqual(definition.id, original.id);
  assert.deepEqual(published, definition);
  assert.deepEqual(definition.composition, compose);
  // New definitions derive their Faust addresses from their own identity, not
  // the namespace of the historical reference. Preserve every other control field.
  assert.deepEqual(
    definition.parameters,
    original.parameters.map((p) => ({ ...p, address: '/' + compose.name + '/' + p.id })),
  );
  assert.deepEqual(definition.implementation.compilerOptions, original.implementation.compilerOptions);
  assert.deepEqual(definition.implementation.libraries, original.implementation.libraries);
  assert.deepEqual(definition.publicInterface, original.publicInterface);
  assert.ok(compose.nodes.every((n) => primitives.some((p) => p.symbol === n.primitive)));
  assert.equal(compose.nodes.find((n) => n.primitive === 'selectTable').inputs.table.constant.value.length, 16);
  assert.equal(compose.nodes.filter((n) => n.primitive === 'krClock').length, 1);
  assert.equal(compose.nodes.filter((n) => n.primitive === 'resonantLowpass').length, 2);
  assert.ok(primitives.find((p) => p.symbol === 'a2k').cadence.blockSamples === 64);
  const instance = inserted.processingGraph.components.find((c) => c.definition.id === definition.id);
  assert.ok(instance);
  assert.deepEqual(
    instance.parameterValues,
    Object.fromEntries(original.parameters.filter((p) => p.role !== 'transport').map((p) => [p.id, p.default])),
  );
  const op = plan.lanes.flatMap((l) => l.ops).find((o) => o.id === instance.id);
  assert.deepEqual(plan.defs[op.def].faust.composition, compose);
  assert.equal(plan.defs[op.def].faust.sourceSha256, definition.revision);
  const catalog = await invoke('getParameters');
  assert.deepEqual(catalog.source.lp.scDsp[definition.id].lfoTargets, catalog.source.lp.scDsp[original.id].lfoTargets);
  // A control-rate signal must not become an audio output by implicit conversion.
  const wrongRate = structuredClone(compose);
  wrongRate.nodes.find((n) => n.id === 'leftFilter').inputs.audio = { node: 'rqSmooth' };
  await invoke('publishFaustComposition', {}, wrongRate, 400);
  const wrongTransport = structuredClone(compose);
  wrongTransport.parameters.find((p) => p.id === 'hostPhase').role = undefined;
  await invoke('publishFaustComposition', {}, wrongTransport, 400);
});
