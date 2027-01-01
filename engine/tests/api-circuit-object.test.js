import test from 'node:test';
import assert from 'node:assert/strict';
import SwaggerUIBundle from 'swagger-ui-dist/swagger-ui-bundle.js';
import { startHarness } from './helpers/api-harness.js';

test('Swagger : exercice quatre bandes par les opérations OpenAPI, moteur arrêté', async (t) => {
  const h = await startHarness({ running: false });
  t.after(() => h.close());
  // Swagger resolution occurs synchronously in this harness's server process.
  // Close the documentation connections before resolving to avoid retaining
  // an idle socket while the event loop is occupied by the resolver.
  const documentationRequest = { headers: { connection: 'close' } };
  const swagger = await fetch(h.base + '/swagger', documentationRequest);
  assert.equal(swagger.status, 200);
  assert.match(await swagger.text(), /swagger-ui-bundle\.js/);
  const bundle = await fetch(h.base + '/swagger/swagger-ui-bundle.js', documentationRequest);
  assert.equal(bundle.status, 200);
  assert.match(bundle.headers.get('content-type'), /javascript/);
  await bundle.arrayBuffer();
  const init = await fetch(h.base + '/swagger/init.js', documentationRequest);
  assert.match(await init.text(), /validatorUrl: null/);

  // The actual Swagger UI bundle's Swagger Client resolves the published
  // document and executes all business operations by operationId. No direct
  // storage, constructors, prebuilt circuit or hand-built URLs.
  const { fn } = SwaggerUIBundle.plugins.SwaggerClient({ configs: {}, getConfigs: () => ({}) });
  const contextUrl = h.base + '/api/openapi.json';
  const published = await fn.fetch({ url: contextUrl, ...documentationRequest });
  t.diagnostic('OpenAPI : HTTP ' + published.status);
  const openapi = published.body;
  assert.equal(published.status, 200);
  assert.equal(openapi.openapi, '3.1.0');
  const resolved = await fn.resolve({ spec: openapi, url: contextUrl });
  assert.deepEqual(resolved.errors ?? [], []);
  t.diagnostic('Résolution OpenAPI : aucune erreur');
  const spec = resolved.spec;
  const schemas = openapi.components.schemas;
  assert.equal(schemas.CircuitContent.properties.lanes.items.$ref, '#/components/schemas/CircuitLane');
  assert.ok(schemas.CircuitComponent.oneOf.some((branch) => branch.properties?.type?.const === 'faust'));
  const invoke = async (operationId, parameters = {}, requestBody, expected = 200) => {
    const req = {
      spec,
      operationId,
      contextUrl,
      parameters,
      requestContentType: 'application/json',
      responseContentType: 'application/json',
      ...(requestBody !== undefined && { requestBody }),
    };
    let response;
    try {
      response = await fn.execute(req);
    } catch (error) {
      if (!error.response) throw new Error(operationId + ' : ' + error.message, { cause: error });
      response = error.response;
    }
    assert.equal(response.status, expected, JSON.stringify(response.body));
    t.diagnostic(operationId + ' → HTTP ' + response.status);
    return response.body;
  };

  const example = (path, method, name) =>
    openapi.paths[path][method].requestBody.content['application/json'].examples[name].value;
  const insertPath = '/api/models/{id}/circuit/components';
  const detailPath = insertPath + '/{componentId}';
  const created = await invoke('createCircuit', {}, example('/api/models/circuits', 'post', 'emptyCircuit'), 201);
  const id = created.id;
  assert.equal(created.processingGraph.components.length, 0);
  const insert = (circuit, name, after, extra = {}) =>
    invoke(
      'insertCircuitComponent',
      { id },
      {
        ...example(insertPath, 'post', name),
        revision: circuit.revision,
        after,
        ...extra,
      },
      201,
    );
  let circuit = await insert(created, 'splitter', {
    objectId: created.processingGraph.routing[0].id,
    portId: 'out',
  });
  const splitter = circuit.processingGraph.components.find((c) => c.splitter);
  const ports = splitter.splitter.bands;
  assert.deepEqual(
    ports.map((band) => band.fromHz),
    [0, 80, 800, 8000],
  );
  const definitionId = example(insertPath, 'post', 'band1').selection.id;
  const definition = await invoke('readComponentDefinition', { id: definitionId });
  assert.deepEqual(
    definition.primitives.map((p) => p.symbol),
    ['timeSamples', 'cycleClock', 'timeWindow', 'silenceGate'],
  );
  assert.deepEqual(definition.specialization, { x: 3 });
  assert.equal(definition.transformation.wetDryAvailable, true);
  assert.equal(definition.capabilities.latency.algorithmicSamples, 0);
  assert.equal(definition.capabilities.latency.measured, false);
  for (const [i, port] of ports.entries()) {
    circuit = await insert(circuit, 'band' + (i + 1), { objectId: splitter.id, portId: port.portId });
  }
  const effects = circuit.processingGraph.components.filter((c) => c.definition.id === definitionId);
  assert.equal(effects.length, 4);
  assert.equal(new Set(effects.map((c) => c.id)).size, 4);
  assert.equal(new Set(effects.map((c) => c.definition.revision)).size, 1);
  for (const [i, instance] of effects.entries()) {
    assert.deepEqual(instance.parameterValues, example(insertPath, 'post', 'band' + (i + 1)).selection.values);
    // Dry is explicitly the corresponding filtered band, not the full input.
    circuit = await insert(
      circuit,
      'wetDry',
      { objectId: instance.id, portId: 'out' },
      {
        dry: { objectId: splitter.id, portId: ports[i].portId },
      },
    );
  }
  assert.deepEqual(await invoke('readCircuit', { id }), circuit);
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
  assert.equal(componentDefinitions.length, 4);
  assert.equal(processingGraph.components.length, 10);
  assert.equal(processingGraph.connections.length, 19);
  const objectPorts = new Map([
    [input.id, input.ports],
    ...output.map((o) => [o.id, o.ports]),
    ...processingGraph.routing.map((o) => [o.id, o.ports]),
    ...processingGraph.components.map((o) => [o.id, o.ports]),
  ]);
  for (const connection of processingGraph.connections)
    for (const endpoint of [connection.source, connection.destination])
      assert.ok(objectPorts.get(endpoint.objectId)?.some((p) => p.id === endpoint.portId));
  const mixes = processingGraph.components.filter((c) => c.wetDry);
  assert.equal(mixes.length, 4);
  for (const [i, mix] of mixes.entries()) {
    assert.deepEqual(mix.wetDry.dry, { objectId: splitter.id, portId: ports[i].portId });
    assert.deepEqual(mix.wetDry.wet, { objectId: effects[i].id, portId: 'out' });
    assert.equal(mix.parameterValues.wetPct, 100);
  }
  const first = effects[0];
  const detail = await invoke('readCircuitComponent', { id, componentId: first.id });
  assert.deepEqual(detail.instance, first);
  assert.deepEqual(detail.definition, definition);
  const plan = (await invoke('readPortableModel', { id })).portable;
  const active = plan.lanes
    .flatMap((lane) => lane.ops)
    .filter((op) => effects.some((instance) => instance.id === op.id));
  assert.equal(active.length, 4);
  assert.equal(new Set(active.map((op) => op.def)).size, 1);

  const update = (model, componentId, name, expected = 200) =>
    invoke(
      'editCircuitComponent',
      { id, componentId },
      {
        ...example(detailPath, 'patch', name),
        revision: model.revision,
      },
      expected,
    );
  let updated = await update(circuit, first.id, 'duration');
  assert.equal(updated.processingGraph.components.find((c) => c.id === first.id).parameterValues.y, 12);
  for (const instance of effects.slice(1))
    assert.deepEqual(
      updated.processingGraph.components.find((c) => c.id === instance.id),
      instance,
    );
  await update(circuit, first.id, 'duration', 409);
  updated = await update(updated, mixes[0].id, 'mix');
  assert.equal(updated.processingGraph.components.find((c) => c.id === mixes[0].id).parameterValues.wetPct, 65);
  // Restore 100% Wet explicitly: the requested silence remains a full mute.
  const restored = await invoke(
    'editCircuitComponent',
    { id, componentId: mixes[0].id },
    {
      revision: updated.revision,
      values: { wetPct: 100 },
    },
  );

  // Evidence of the actual four-band circuit, before the independent removal test.
  t.diagnostic(
    'Circuit construit : ' +
      JSON.stringify({
        id,
        revision: restored.revision,
        bands: ports,
        effects: restored.processingGraph.components
          .filter((c) => c.definition.id === definitionId)
          .map((c) => ({ id: c.id, values: c.parameterValues })),
        wetDry: restored.processingGraph.components
          .filter((c) => c.wetDry)
          .map((c) => ({ id: c.id, value: c.parameterValues.wetPct })),
      }),
  );
  if (process.env.SCMIXER_SWAGGER_TRACE === '1') t.diagnostic('Réponse Circuit : ' + JSON.stringify(restored));
  const remove = (model, componentId) =>
    invoke('removeCircuitComponent', { id, componentId, revision: model.revision });
  // Remove only the mix and effect of band 1 after explicitly checking the
  // complete circuit: the remaining branches retain their identities and values.
  const withoutMix = await remove(restored, mixes[0].id);
  const removed = await remove(withoutMix, first.id);
  assert.equal(
    removed.processingGraph.components.some((c) => c.id === first.id),
    false,
  );
  assert.equal(removed.processingGraph.components.length, 8);
  for (const instance of [...effects.slice(1), ...mixes.slice(1)])
    assert.deepEqual(
      removed.processingGraph.components.find((c) => c.id === instance.id),
      instance,
    );
  assert.deepEqual(await invoke('readCircuit', { id }), removed);
  const model = await invoke('readCircuitModel');
  assert.equal(model.root, '#/components/schemas/Circuit');
  for (const [name, schema] of Object.entries(model.components.schemas)) assert.deepEqual(schema, schemas[name]);
  await invoke('readCircuit', { id: 'preset-99999' }, undefined, 404);
});
