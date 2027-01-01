import test from 'node:test';
import assert from 'node:assert/strict';
import { startHarness } from './helpers/api-harness.js';

test('Swagger : contrat du circuit et création du modèle quatre bandes, moteur arrêté', async (t) => {
  const h = await startHarness({ running: false });
  t.after(() => h.close());
  const swagger = await fetch(h.base + '/swagger');
  assert.equal(swagger.status, 200);
  assert.match(await swagger.text(), /swagger-ui-bundle\.js/);
  const bundle = await fetch(h.base + '/swagger/swagger-ui-bundle.js');
  assert.equal(bundle.status, 200);
  assert.match(bundle.headers.get('content-type'), /javascript/);
  await bundle.arrayBuffer();
  const init = await fetch(h.base + '/swagger/init.js');
  assert.match(await init.text(), /validatorUrl: null/);

  const { body: spec } = await h.call('GET', '/api/openapi.json');
  const schemas = spec.components.schemas;
  assert.equal(schemas.CircuitContent.properties.lanes.items.$ref, '#/components/schemas/CircuitLane');
  assert.ok(schemas.CircuitComponent.oneOf.some((branch) => branch.properties?.type?.const === 'faust'));
  // All generated references resolve inside the document, including the
  // recursive JSON values used by the existing variant settings.
  function checkRefs(value) {
    if (!value || typeof value !== 'object') return;
    if (value.$ref) {
      assert.match(value.$ref, /^#\/components\/schemas\//);
      let target = spec;
      for (const token of value.$ref.slice(2).split('/'))
        target = target?.[token.replaceAll('~1', '/').replaceAll('~0', '~')];
      assert.ok(target, 'Référence non résolue : ' + value.$ref);
    }
    for (const child of Object.values(value)) checkRefs(child);
  }
  for (const [name, schema] of Object.entries(schemas)) if (name.startsWith('Circuit')) checkRefs(schema);

  // The same examples are executable in Swagger, with the IDs and revisions
  // returned by the preceding command. No direct construction or store access.
  const example =
    spec.paths['/api/models/circuits'].post.requestBody.content['application/json'].examples.emptyCircuit.value;
  const created = await h.call('POST', '/api/models/circuits', example);
  assert.equal(created.status, 201, JSON.stringify(created.body));
  const id = created.body.id;
  const url = '/api/models/' + id + '/circuit';
  assert.equal(created.body.processingGraph.components.length, 0);
  const examples =
    spec.paths['/api/models/{id}/circuit/components'].post.requestBody.content['application/json'].examples;
  const insert = async (circuit, example, objectId, portId) => {
    const response = await h.call('POST', url + '/components', {
      ...example.value,
      revision: circuit.revision,
      after: { objectId, portId },
    });
    assert.equal(response.status, 201, JSON.stringify(response.body));
    return response.body;
  };
  let circuit = await insert(created.body, examples.splitter, created.body.processingGraph.routing[0].id, 'out');
  const splitter = circuit.processingGraph.components.find((c) => c.splitter);
  const ports = splitter.splitter.bands;
  assert.deepEqual(
    ports.map((band) => band.fromHz),
    [0, 80, 800, 8000],
  );
  for (const [i, port] of ports.entries()) {
    circuit = await insert(circuit, examples['band' + (i + 1)], splitter.id, port.portId);
  }
  const object = await h.call('GET', url);
  assert.equal(object.status, 200);
  assert.deepEqual(object.body, circuit);
  const { processingGraph, componentDefinitions, input, output } = circuit;
  assert.ok(!('content' in circuit));
  assert.deepEqual(
    input.ports.map((p) => [p.role, p.channels, p.optional]),
    [
      ['main', 2, false],
      ['sidechain', 2, true],
    ],
  );
  assert.equal(output.length, 1);
  assert.equal(componentDefinitions.length, 3);
  assert.equal(processingGraph.components.length, 6);
  assert.equal(processingGraph.connections.length, 11);
  const objectPorts = new Map([
    [input.id, input.ports],
    ...output.map((o) => [o.id, o.ports]),
    ...processingGraph.routing.map((o) => [o.id, o.ports]),
    ...processingGraph.components.map((o) => [o.id, o.ports]),
  ]);
  for (const c of processingGraph.connections)
    for (const e of [c.source, c.destination]) assert.ok(objectPorts.get(e.objectId)?.some((p) => p.id === e.portId));

  const instances = processingGraph.components.filter((c) => c.definition.id === 'faust.micro-silences.3');
  assert.equal(instances.length, 4);
  assert.equal(new Set(instances.map((c) => c.id)).size, 4);
  assert.equal(new Set(instances.map((c) => c.definition.revision)).size, 1);
  for (const [i, instance] of instances.entries())
    assert.deepEqual(instance.parameterValues, examples['band' + (i + 1)].value.selection.values);

  const first = instances[0];
  const detail = await h.call('GET', url + '/components/' + first.id);
  assert.equal(detail.status, 200);
  assert.deepEqual(detail.body.instance, first);
  assert.equal(detail.body.definition.id, first.definition.id);
  const definition = await h.call('GET', '/api/components/' + first.definition.id);
  assert.equal(definition.status, 200);
  assert.deepEqual(
    definition.body.descriptor.primitives.map((p) => p.symbol),
    ['timeSamples', 'cycleClock', 'timeWindow', 'silenceGate'],
  );
  const plan = (await h.call('GET', '/api/models/' + id)).body.portable;
  const active = plan.lanes
    .flatMap((lane) => lane.ops)
    .filter((op) => instances.some((instance) => instance.id === op.id));
  assert.equal(active.length, 4);
  assert.equal(new Set(active.map((op) => op.def)).size, 1);

  const patchExample =
    spec.paths['/api/models/{id}/circuit/components/{componentId}'].patch.requestBody.content['application/json']
      .examples.duration.value;
  const componentUrl = url + '/components/' + first.id;
  const updated = await h.call('PATCH', componentUrl, { ...patchExample, revision: circuit.revision });
  assert.equal(updated.status, 200, JSON.stringify(updated.body));
  const edited = updated.body.processingGraph.components.find((c) => c.id === first.id);
  assert.equal(edited.parameterValues.y, 12);
  for (const instance of instances.slice(1))
    assert.deepEqual(
      updated.body.processingGraph.components.find((c) => c.id === instance.id),
      instance,
    );
  assert.equal((await h.call('PATCH', componentUrl, { ...patchExample, revision: circuit.revision })).status, 409);

  const removed = await h.call('DELETE', componentUrl + '?revision=' + updated.body.revision);
  assert.equal(removed.status, 200, JSON.stringify(removed.body));
  assert.equal(
    removed.body.processingGraph.components.some((c) => c.id === first.id),
    false,
  );
  assert.equal(removed.body.processingGraph.components.length, 5);
  for (const instance of instances.slice(1))
    assert.deepEqual(
      removed.body.processingGraph.components.find((c) => c.id === instance.id),
      instance,
    );
  assert.deepEqual((await h.call('GET', url)).body, removed.body);
  const model = (await h.call('GET', '/api/circuit-model')).body;
  assert.equal(model.root, '#/components/schemas/Circuit');
  for (const [name, schema] of Object.entries(model.components.schemas)) {
    assert.deepEqual(schema, schemas[name]);
    checkRefs(schema);
  }
  assert.equal((await h.call('GET', '/api/models/preset-99999/circuit')).status, 404);
});
