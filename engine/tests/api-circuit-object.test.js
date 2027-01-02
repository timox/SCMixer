import test from 'node:test';
import assert from 'node:assert/strict';
import { once } from 'node:events';
import { gunzipSync } from 'node:zlib';
import { WebSocket } from 'ws';
import { swaggerClient } from './helpers/swagger-client.js';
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
  const { openapi, invoke, example } = await swaggerClient(h.base, (line) => t.diagnostic(line));
  const schemas = openapi.components.schemas;
  assert.equal(schemas.CircuitContent.properties.lanes.items.$ref, '#/components/schemas/CircuitLane');
  assert.ok(schemas.CircuitComponent.oneOf.some((branch) => branch.properties?.type?.const === 'faust'));
  const composition = example('/api/components/compositions', 'post', 'microSilences');
  const primitives = await invoke('listFaustPrimitives');
  for (const node of composition.nodes) assert.ok(primitives.some((p) => p.symbol === node.primitive));
  const cyclic = structuredClone(composition);
  cyclic.nodes.find((n) => n.id === 'muted').inputs.a = { node: 'muted' };
  await invoke('publishFaustComposition', {}, cyclic, 409);
  const mismatch = structuredClone(composition);
  mismatch.nodes.find((n) => n.id === 'left').inputs.audio = { node: 'clock' };
  await invoke('publishFaustComposition', {}, mismatch, 400);
  const definition = await invoke('publishFaustComposition', {}, composition, 201);
  const definitionId = definition.id;
  assert.equal(definition.nature, 'composite');
  assert.deepEqual(definition.composition, composition);
  assert.equal(definition.composition.nodes.filter((n) => n.primitive === 'timeWindow').length, 3);
  assert.equal(definition.composition.nodes.filter((n) => n.primitive === 'cycleClock').length, 1);
  assert.deepEqual(await invoke('publishFaustComposition', {}, composition), definition);
  assert.deepEqual(await invoke('readComponentDefinition', { id: definitionId }), definition);
  assert.deepEqual(await invoke('listFaustCompositions'), [definition]);
  const parameterCatalog = await invoke('getParameters');
  assert.deepEqual(
    parameterCatalog.source.lp.scDsp[definitionId].parameters.map((p) => p.name),
    composition.parameters.map((p) => p.id),
  );
  if (process.env.SCMIXER_SWAGGER_TRACE === '1') t.diagnostic('Composition publiée : ' + JSON.stringify(definition));
  const insertPath = '/api/models/{id}/circuit/components';
  const detailPath = insertPath + '/{componentId}';
  let created = await invoke('createCircuit', {}, example('/api/models/circuits', 'post', 'emptyCircuit'), 201);
  const id = created.id;
  assert.equal(created.processingGraph.components.length, 0);
  const transit = created.processingGraph.routing[0].id;
  const outputPort = { objectId: created.output[0].id, portId: 'out' };
  const existing = created.processingGraph.connections
    .filter((edge) => edge.routingOwner === transit)
    .map(({ destination, levelDb, mute, channelMap }) => ({
      destination,
      levelDb,
      mute,
      ...(channelMap && { channelMap }),
    }));
  const routing = (model, fields, status = 200) =>
    invoke('editCircuitRouting', { id }, { revision: model.revision, ...fields }, status);
  created = await routing(created, { type: 'createBus', name: 'Branche', width: 2, destinations: [] });
  const branch = created.processingGraph.routing.find((o) => o.id !== transit).id;
  const routeTo = (destination) => ({
    destination,
    levelDb: 0,
    mute: false,
    channelMap: [
      { from: 1, to: 1 },
      { from: 2, to: 2 },
    ],
  });
  created = await routing(created, {
    type: 'destinations',
    objectId: transit,
    destinations: [routeTo({ objectId: branch, portId: 'main' })],
  });
  await routing(
    created,
    { type: 'destinations', objectId: branch, destinations: [routeTo({ objectId: transit, portId: 'main' })] },
    409,
  );
  created = await routing(created, { type: 'destinations', objectId: branch, destinations: [routeTo(outputPort)] });
  assert.ok(
    created.processingGraph.connections.some(
      (edge) => edge.routingOwner === branch && edge.destination.objectId === outputPort.objectId,
    ),
  );
  await routing(created, { type: 'removeBus', objectId: branch }, 409);
  created = await routing(created, { type: 'destinations', objectId: transit, destinations: existing });
  created = await routing(created, { type: 'removeBus', objectId: branch });
  assert.equal(created.processingGraph.routing.length, 1);
  const insert = (circuit, name, after, extra = {}) => {
    const body = example(insertPath, 'post', name);
    return invoke(
      'insertCircuitComponent',
      { id },
      {
        ...body,
        revision: circuit.revision,
        after,
        ...(body.selection && { selection: { ...body.selection, id: definitionId } }),
        ...extra,
      },
      201,
    );
  };
  let circuit = await insert(created, 'splitter', {
    objectId: created.processingGraph.routing[0].id,
    portId: 'out',
  });
  const splitter = circuit.processingGraph.components.find((c) => c.splitter);
  const edit = (model, componentId, fields) =>
    invoke('editCircuitComponent', { id, componentId }, { revision: model.revision, ...fields });
  circuit = await edit(circuit, splitter.id, { cut: { hz: 400, remove: false } });
  assert.equal(circuit.processingGraph.components.find((c) => c.id === splitter.id).splitter.bands.length, 5);
  circuit = await edit(circuit, splitter.id, { cut: { hz: 400, remove: true } });
  const ports = circuit.processingGraph.components.find((c) => c.id === splitter.id).splitter.bands;
  assert.deepEqual(
    ports.map((band) => band.fromHz),
    [0, 80, 800, 8000],
  );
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
  const binding = {
    source: { instanceId: effects[1].id, parameterId: 'y' },
    destination: { instanceId: effects[0].id, parameterId: 'y' },
    depth: 2,
  };
  circuit = await edit(circuit, effects[0].id, { parameterBindings: [binding] });
  assert.deepEqual(circuit.processingGraph.parameterBindings, [binding]);
  circuit = await edit(circuit, effects[0].id, { parameterBindings: [] });
  assert.deepEqual(circuit.processingGraph.parameterBindings, []);
  circuit = await insert(circuit, 'band1', { objectId: effects[0].id, portId: 'out' });
  const added = circuit.processingGraph.components.find(
    (c) => c.definition.id === definitionId && !effects.some((e) => e.id === c.id),
  );
  circuit = await edit(circuit, added.id, { after: { objectId: splitter.id, portId: ports[0].portId } });
  assert.ok(
    circuit.processingGraph.connections.some(
      (c) => c.source.objectId === added.id && c.destination.objectId === effects[0].id,
    ),
  );
  circuit = await invoke('removeCircuitComponent', { id, componentId: added.id, revision: circuit.revision });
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
    const mixDefinition = componentDefinitions.find(
      (d) => d.id === mix.definition.id && d.revision === mix.definition.revision,
    );
    assert.equal(mixDefinition.id, 'scmixer.wetDry');
    assert.ok(mixDefinition.parameters.some((p) => p.id === 'wetPct' && p.type === 'number'));
  }
  const first = effects[0];
  const detail = await invoke('readCircuitComponent', { id, componentId: first.id });
  assert.deepEqual(detail.instance, first);
  assert.deepEqual(detail.definition, definition);
  const plan = (await invoke('getModelsById', { id })).portable;
  const active = plan.lanes
    .flatMap((lane) => lane.ops)
    .filter((op) => effects.some((instance) => instance.id === op.id));
  assert.equal(active.length, 4);
  assert.equal(new Set(active.map((op) => op.def)).size, 1);
  assert.deepEqual(plan.defs[active[0].def].faust.composition, composition);
  assert.equal(plan.defs[active[0].def].faust.sourceSha256, definition.revision);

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
  let restored = await invoke(
    'editCircuitComponent',
    { id, componentId: mixes[0].id },
    {
      revision: updated.revision,
      values: { wetPct: 100 },
    },
  );

  // The legacy family renderer shows branch faders as well as processing
  // controls. Their canonical slot IDs must be exposed, unless constant.
  const automaticModel = await invoke('getModelsById', { id });
  const branchIds = ports.map((port) => JSON.stringify([port.portId, '@level']));
  assert.ok(branchIds.every((identity) => automaticModel.parameterSlots.some((slot) => slot.identity === identity)));
  const branchDraft = await invoke(
    'putModelsByIdLayout',
    { id },
    {
      revision: restored.revision,
      layoutRevision: '',
      layout: automaticModel.proposal,
      icon: '',
    },
  );
  const branchExport = await invoke(
    'postModelsByIdExport',
    { id },
    {
      revision: restored.revision,
      layoutRevision: branchDraft.layoutRevision,
      vst3Name: 'CI Four Bands',
    },
  );
  assert.ok(
    branchIds.every((identity) => branchExport.hostInterface.find((slot) => slot.identity === identity).automatable),
  );
  const hidden = structuredClone(branchDraft.layout);
  hidden.interface ??= {};
  hidden.interface.constants = [...(hidden.interface.constants ?? []), 'band.level'];
  const hiddenDraft = await invoke('putModelsByIdLayout', { id }, { ...branchDraft, layout: hidden });
  const hiddenExport = await invoke(
    'postModelsByIdExport',
    { id },
    {
      revision: restored.revision,
      layoutRevision: hiddenDraft.layoutRevision,
      vst3Name: 'CI Four Bands',
    },
  );
  assert.ok(
    branchIds.every((identity) => !hiddenExport.hostInterface.find((slot) => slot.identity === identity).automatable),
  );

  // Expose one of four identical instances, a different field of the
  // second, and Wet/Dry. Neither a shared family nor a layout is involved.
  const parameters = [
    { instanceId: first.id, parameterId: 'y' },
    { instanceId: effects[1].id, parameterId: 't2' },
    { instanceId: mixes[0].id, parameterId: 'wetPct' },
  ];
  const expose = (revision, parameters, status = 200) =>
    invoke('editCircuitPublicInterface', { id }, { revision, parameters }, status);
  const oldRevision = restored.revision;
  await expose(oldRevision, [{ instanceId: first.id, parameterId: 'unknown' }], 400);
  await expose(oldRevision, [parameters[0], parameters[0]], 400);
  const previousGraph = restored.processingGraph;
  restored = await expose(oldRevision, parameters);
  assert.notEqual(restored.revision, oldRevision);
  assert.deepEqual(restored.processingGraph, previousGraph);
  assert.equal(restored.publicInterface.status, 'defined');
  assert.deepEqual(
    new Set(restored.publicInterface.parameters.map((p) => JSON.stringify(p.targets[0]))),
    new Set(parameters.map((p) => JSON.stringify(p))),
  );
  await expose(oldRevision, [], 409);
  await invoke('removeCircuitComponent', { id, componentId: first.id, revision: restored.revision }, undefined, 400);

  // The graph is fixed. The existing Studio layout is the only graphical
  // document; publish two named panels from it, then apply one without editing
  // a processing instance or duplicating the rendering implementation.
  const layoutModel = await invoke('getModelsById', { id });
  const family = first.presentation.family;
  assert.equal(family, definition.id);
  const compactLayout = structuredClone(layoutModel.proposal);
  const visual = (compactLayout.interface ??= {});
  (visual.dsp ??= {})[family] = { label: 'Micro compacte', columns: 2, order: [family + '.y', family + '.cycleMs'] };
  visual.shapes = { [family + '.y']: 'arc' };
  visual.constants = [family + '.t2'];
  const compactSaved = await invoke(
    'putModelsByIdLayout',
    { id },
    {
      revision: restored.revision,
      layoutRevision: layoutModel.maquette.layoutRevision,
      layout: compactLayout,
      icon: '',
    },
  );
  const publish = (name, layoutRevision, expected = 201) =>
    invoke(
      'publishComponentPresentation',
      { id, componentId: first.id },
      { revision: restored.revision, layoutRevision, name },
      expected,
    );
  const ws = new WebSocket('ws://127.0.0.1:' + h.port + '/api/ws');
  const publicationEvents = [];
  ws.on('message', (raw) => {
    const message = JSON.parse(String(raw));
    if (message.type === 'componentPresentations.changed') publicationEvents.push(message.data);
  });
  t.after(() => ws.close());
  await once(ws, 'open', { signal: AbortSignal.timeout(5000) });
  const compact = await publish('Compacte', compactSaved.layoutRevision);
  assert.deepEqual(compact.definition, first.definition);
  assert.deepEqual(compact.layout.interface, { dsp: { [family]: visual.dsp[family] }, shapes: visual.shapes });
  assert.equal((await publish('Compacte', compactSaved.layoutRevision, 200)).id, compact.id);
  assert.deepEqual(await invoke('readComponentPresentation', { presentationId: compact.id }), compact);

  const detailedLayout = structuredClone(compactSaved.layout);
  detailedLayout.interface.dsp[family] = {
    label: 'Micro détaillée',
    columns: 4,
    order: [family + '.cycleMs', family + '.y', family + '.t0', family + '.t1'],
  };
  detailedLayout.interface.shapes[family + '.y'] = 'classic';
  const detailedSaved = await invoke(
    'putModelsByIdLayout',
    { id },
    {
      revision: restored.revision,
      layoutRevision: compactSaved.layoutRevision,
      layout: detailedLayout,
      icon: '',
    },
  );
  const detailed = await publish('Détaillée', detailedSaved.layoutRevision);
  assert.notEqual(detailed.id, compact.id);
  const pong = once(ws, 'pong', { signal: AbortSignal.timeout(5000) });
  ws.ping();
  await pong;
  assert.deepEqual(
    publicationEvents,
    [compact, detailed].map(({ id, name, definition }) => ({
      id,
      revision: id,
      definition,
      presentation: { id, name },
    })),
  );

  const publishedDefinition = await invoke('readComponentDefinition', { id: definitionId });
  assert.deepEqual(new Set(publishedDefinition.presentations.map((p) => p.id)), new Set([compact.id, detailed.id]));
  assert.equal(publishedDefinition.publicInterface.status, 'defined');
  assert.deepEqual(
    publishedDefinition.publicInterface.parameters.map((p) => p.id),
    ['cycleMs', 'y', 't0', 't1', 't2'],
  );

  const apply = (circuitId, componentId, revision, layoutRevision, presentationId, expected = 200) =>
    invoke(
      'applyComponentPresentation',
      { id: circuitId, componentId },
      { revision, layoutRevision, presentationId },
      expected,
    );
  await apply(id, first.id, restored.revision, compactSaved.layoutRevision, compact.id, 409);
  const selected = await apply(id, effects[1].id, restored.revision, detailedSaved.layoutRevision, compact.id);
  assert.deepEqual(selected.layout, compactSaved.layout);
  const graphicCircuit = await invoke('readCircuit', { id });
  assert.equal(graphicCircuit.revision, restored.revision);
  assert.deepEqual(graphicCircuit.processingGraph.connections, restored.processingGraph.connections);
  const audioComponent = ({ presentation: _presentation, ...component }) => component;
  assert.deepEqual(
    graphicCircuit.processingGraph.components.map(audioComponent),
    restored.processingGraph.components.map(audioComponent),
  );
  assert.deepEqual(graphicCircuit.publicInterface, restored.publicInterface);
  // A field hidden by the family maquette remains publicly automatable on
  // exactly the chosen instance. The other three instances are independent.
  const exported = await invoke(
    'postModelsByIdExport',
    { id },
    {
      revision: restored.revision,
      layoutRevision: selected.layoutRevision,
      vst3Name: 'CI Microphone',
    },
  );
  assert.deepEqual(
    new Set(exported.hostInterface.filter((p) => p.automatable).map((p) => p.identity)),
    new Set(parameters.map((p) => JSON.stringify([p.instanceId, p.parameterId]))),
  );
  assert.equal(exported.hostInterface.filter((p) => p.automatable).length, 3);
  // The actual build API sends precisely this validated description to the
  // integrated workflow, never a separate, independently assembled graph.
  const realFetch = globalThis.fetch;
  let sent;
  globalThis.fetch = (url, options) => {
    if (!String(url).startsWith('https://api.github.com/')) return realFetch(url, options);
    sent = { url: String(url), ...JSON.parse(options.body) };
    return Promise.resolve(new Response(null, { status: 204 }));
  };
  try {
    const target = { repository: 'timox/SCMixer', ref: 'main' };
    const settings = await h.call('PUT', '/api/github', { ...target, token: 'test_token' });
    assert.equal(settings.status, 200);
    const build = {
      revision: restored.revision,
      layoutRevision: selected.layoutRevision,
      vst3Name: exported.modelName,
      target,
    };
    const accepted = await invoke('postModelsByIdBuild', { id }, build, 202);
    assert.equal(accepted.runs, 'https://github.com/timox/SCMixer/actions/workflows/vst3.yml');
    assert.equal(sent.url, 'https://api.github.com/repos/timox/SCMixer/actions/workflows/vst3.yml/dispatches');
    assert.deepEqual(JSON.parse(gunzipSync(Buffer.from(sent.inputs.model.slice(13), 'base64'))), exported);
  } finally {
    globalThis.fetch = realFetch;
  }

  assert.equal(
    graphicCircuit.processingGraph.components.find((c) => c.id === first.id).presentation.layoutRevision,
    selected.layoutRevision,
  );
  // Same immutable asset in a different circuit with no pre-existing drawing.
  const other = await invoke(
    'createCircuit',
    {},
    { ...example('/api/models/circuits', 'post', 'emptyCircuit'), name: 'Réutilisation présentation' },
    201,
  );
  const otherCircuit = await invoke(
    'insertCircuitComponent',
    { id: other.id },
    {
      ...example(insertPath, 'post', 'band1'),
      selection: { ...example(insertPath, 'post', 'band1').selection, id: definitionId },
      revision: other.revision,
      after: { objectId: other.processingGraph.routing[0].id, portId: 'out' },
    },
    201,
  );
  const otherInstance = otherCircuit.processingGraph.components[0];
  const otherLayout = await apply(other.id, otherInstance.id, otherCircuit.revision, '', detailed.id);
  assert.deepEqual(otherLayout.layout.interface.dsp[family], detailed.layout.interface.dsp[family]);
  assert.ok(!otherLayout.layout.interface.constants);
  const reused = await invoke('readCircuit', { id: other.id });
  assert.equal(reused.revision, otherCircuit.revision);
  assert.deepEqual(reused.processingGraph.components[0].parameterValues, otherInstance.parameterValues);
  // The originating maquette and its public-interface selection are unchanged.
  assert.deepEqual((await invoke('getModelsById', { id })).maquette.layout, selected.layout);
  t.diagnostic('Présentations publiées via Swagger et réutilisées : ' + JSON.stringify([compact.id, detailed.id]));
  if (process.env.SCMIXER_SWAGGER_TRACE === '1')
    t.diagnostic(
      'Réponse graphique : ' +
        JSON.stringify({ graphicCircuit, presentations: [compact, detailed], applied: selected, reused }),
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
  const deselected = await expose(restored.revision, [parameters[1]]);
  const withoutMix = await remove(deselected, mixes[0].id);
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

test('Circuit : les identifiants SC-DSP annoncés permettent de lire, régler et lier les paramètres', async (t) => {
  const h = await startHarness({ running: false });
  t.after(() => h.close());
  const call = async (method, path, body, expected = 200) => {
    const response = await h.call(method, path, body);
    assert.equal(response.status, expected, JSON.stringify(response.body));
    return response.body;
  };
  const sheets = Object.values((await call('GET', '/api/parameters')).source.lp.scDsp);
  let circuit = await call(
    'POST',
    '/api/models/circuits',
    { name: 'Identités SC-DSP', template: 'vst3Circuit', draft: true },
    201,
  );
  const modelPath = '/api/models/' + circuit.id;
  const path = modelPath + '/circuit/components';
  const insert = async (id, objectId) => {
    const sheet = sheets.find((s) => s.id === id);
    assert.ok(sheet?.variantId);
    circuit = await call(
      'POST',
      path,
      {
        revision: circuit.revision,
        after: { objectId, portId: 'out' },
        type: 'effect',
        selection: sheet.variantId,
      },
      201,
    );
    return circuit.processingGraph.components.at(-1);
  };
  const volume = await insert('scmixer.volume', circuit.processingGraph.routing[0].id);
  const filter = await insert('gfx.lpf', volume.id);
  const read = (instance) => call('GET', path + '/' + instance.id);
  const volumeDetail = await read(volume);
  assert.deepEqual(
    volumeDetail.definition.parameters.map(({ id }) => id),
    ['volume'],
  );
  assert.deepEqual(volumeDetail.instance.parameterValues, { volume: 1 });
  const volumeParameter = volumeDetail.definition.parameters[0];
  const filterDetail = await read(filter);
  assert.deepEqual(
    filterDetail.definition.parameters.map(({ id }) => id),
    ['hz', 'levelDb'],
  );
  const level = filterDetail.definition.parameters[1];
  assert.deepEqual([volumeParameter.min, volumeParameter.max, level.min, level.max], [0, 1, -120, 12]);
  const edit = async (instance, values) => {
    circuit = await call('PATCH', path + '/' + instance.id, { revision: circuit.revision, values });
  };
  await edit(volume, { [volumeParameter.id]: 0.4 });
  await edit(filter, { [level.id]: -6 });
  const edited = await read(volume);
  assert.deepEqual(edited.instance.parameterValues, { volume: 0.4 });
  assert.deepEqual(edited.definition, volumeDetail.definition);
  assert.deepEqual((await read(filter)).instance.parameterValues, { hz: 440, levelDb: -6 });
  for (const values of [{ mxVar0: 0.5 }, { volume: 1.1 }])
    await call('PATCH', path + '/' + volume.id, { revision: circuit.revision, values }, 400);
  assert.deepEqual(await call('GET', modelPath + '/circuit'), circuit);

  // L'API des couloirs et la fabrication conservent les adresses historiques.
  const owner = circuit.processingGraph.routing[0].id;
  const lanesPath = '/api/lanes/' + owner;
  const query = '?model=' + circuit.id;
  const lane = await call('GET', lanesPath + query);
  const link = { sourceStep: volume.id, sourceControl: 'mxVar0', targetControl: 'mxVar1', depth: -6 };
  await call('PATCH', lanesPath + '/steps/' + filter.id + query, { revision: lane.revision, parameterLinks: [link] });
  const linked = await call('GET', modelPath + '/circuit');
  assert.deepEqual(linked.processingGraph.parameterBindings, [
    {
      source: { instanceId: volume.id, parameterId: volumeParameter.id },
      destination: { instanceId: filter.id, parameterId: level.id },
      depth: -6,
    },
  ]);
  const graph = (await call('GET', modelPath)).portable;
  const ops = graph.lanes.flatMap((l) => l.ops);
  const volumeOp = ops.find((op) => op.id === volume.id);
  const filterOp = ops.find((op) => op.id === filter.id);
  assert.equal(volumeOp.args.mxVar0, 0.4);
  assert.ok(!('volume' in volumeOp.args));
  assert.equal(filterOp.args.mxVar1, -6);
  assert.deepEqual(filterOp.parameterLinks, [link]);

  // The directly insertable EQ is a native stage, not a SC-DSP variant.
  const equalizer = (await call('GET', '/api/parameters')).output.eq.vst3Effect;
  circuit = await call(
    'POST',
    path,
    {
      revision: linked.revision,
      after: { objectId: filter.id, portId: 'out' },
      type: 'effect',
      selection: equalizer.variantId,
    },
    201,
  );
  const eq = circuit.processingGraph.components.at(-1);
  const eqDetail = await read(eq);
  const frequency = eqDetail.definition.parameters.find(({ id }) => id === 'eqBand1Freq');
  assert.ok(frequency, JSON.stringify(eqDetail.definition.parameters));
  await edit(eq, { [frequency.id]: 120 });
  assert.equal((await read(eq)).instance.parameterValues.eqBand1Freq, 120);
  await call('PATCH', path + '/' + eq.id, { revision: circuit.revision, values: { eqBand1Freq: -1 } }, 400);
  assert.equal((await read(eq)).instance.parameterValues.eqBand1Enabled, false);
  await edit(eq, { eqBand1Enabled: true, eqBand1Notch: true });
  const activeBand = (await read(eq)).instance.parameterValues;
  assert.equal(activeBand.eqBand1Enabled, true);
  assert.equal(activeBand.eqBand1Notch, true);
  await call('PATCH', path + '/' + eq.id, { revision: circuit.revision, values: { eqBand1Enabled: 1 } }, 400);
  await call('PATCH', path + '/' + volume.id, { revision: circuit.revision, values: { volume: true } }, 400);
});
