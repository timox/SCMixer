import test from 'node:test';
import assert from 'node:assert/strict';
import { gunzipSync } from 'node:zlib';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { startHarness, fakeTimoxVasio } from './helpers/api-harness.js';
import { morsureSwagger } from './helpers/morsure-swagger.js';
import { swaggerClient } from './helpers/swagger-client.js';

const root = fileURLToPath(new URL('../../', import.meta.url));

test('Swagger : l’atelier par instance produit la description compilable, indépendamment de l’exposition hôte', async (t) => {
  const h = await startHarness({ running: false });
  t.after(() => h.close());
  const { definition, inserted, invoke } = await morsureSwagger(h.base);
  const id = inserted.id;
  const first = inserted.processingGraph.components[0];
  const circuit = await invoke(
    'insertCircuitComponent',
    { id },
    {
      revision: inserted.revision,
      type: 'effect',
      after: { objectId: first.id, portId: 'out' },
      selection: definition.id,
    },
    201,
  );
  const second = circuit.processingGraph.components.find((component) => component.id !== first.id);
  const before = await invoke('getModelsById', { id });
  const selected = before.publicInterface.availableParameters
    .filter((parameter) => parameter.instanceId === first.id && parameter.type === 'number')
    .map(({ parameterId }) => ({ id: parameterId }))
    .slice(0, 3);
  assert.ok(selected.length >= 2);
  const target = (instance, parameter = selected[0].id) => ({ instanceId: instance.id, parameterId: parameter });
  // Only the first instance's *other* parameter is automated by the host;
  // the two visual controls bind the same definition in separate instances.
  const exposed = target(first, selected[1].id);
  const configured = await invoke(
    'editCircuitPublicInterface',
    { id },
    {
      revision: circuit.revision,
      parameters: [exposed],
    },
  );
  const model = await invoke('getModelsById', { id });
  assert.deepEqual(model.portable, before.portable);
  assert.deepEqual(model.publicInterface, configured.publicInterface);
  const identity = (ref) => JSON.stringify([ref.instanceId, ref.parameterId]);
  const slot = (ref) => model.parameterSlots.find((p) => p.identity === identity(ref));
  assert.ok(slot(target(first)));
  assert.ok(slot(target(second)));
  assert.notEqual(slot(target(first)).key, slot(target(second)).key);
  const control = (ref, label) => ({ kind: 'control', target: ref, render: 'knob', label });
  const layout = {
    interface: {
      presentationMode: 'explicit',
      tabs: ['Détail'],
      pages: {
        0: {
          columns: 4,
          cells: { '#1': 0, '#3': 1 },
          elements: {
            '#1': {
              kind: 'group',
              instanceId: first.id,
              label: 'Morsure A',
              table: { columns: 1, cells: { '#2': 0 }, elements: { '#2': control(target(first), 'A') } },
            },
            '#3': control(target(second), 'B'),
          },
        },
        1: {
          columns: 2,
          cells: { '#4': 0 },
          elements: { '#4': { kind: 'pad', xTarget: target(first), yTarget: target(second), text: 'Deux instances' } },
        },
      },
    },
  };
  const save = (next, expected = 200) =>
    invoke(
      'putModelsByIdLayout',
      { id },
      {
        revision: configured.revision,
        layoutRevision: model.maquette.layoutRevision,
        layout: next,
        icon: '',
      },
      expected,
    );
  const deniedReference = structuredClone(layout);
  deniedReference.interface.pages[0].elements['#3'].target.instanceId = 'inconnu';
  await save(deniedReference, 400);
  const overlap = structuredClone(layout);
  overlap.interface.pages[0].cells['#3'] = 0;
  await save(overlap, 400);
  const mixedLayout = structuredClone(layout);
  mixedLayout.interface.values = {};
  await save(mixedLayout, 400);
  const wrongWidget = structuredClone(layout);
  wrongWidget.interface.pages[0].elements['#3'].render = 'switch';
  await save(wrongWidget, 400);
  const saved = await save(layout);
  const asset = await invoke(
    'publishComponentPresentation',
    { id, componentId: first.id },
    {
      revision: configured.revision,
      layoutRevision: saved.layoutRevision,
      name: 'Panneau local',
      elementId: '#1',
    },
    201,
  );
  assert.deepEqual(asset.layout.interface.pages[0].elements['#1'].table.elements['#2'].target, {
    instanceId: '@self',
    parameterId: selected[0].id,
  });
  const applied = await invoke(
    'applyComponentPresentation',
    { id, componentId: second.id },
    {
      revision: configured.revision,
      layoutRevision: saved.layoutRevision,
      presentationId: asset.id,
      page: 0,
      cell: 2,
    },
  );
  const group = Object.values(applied.layout.interface.pages[0].elements).find(
    (element) => element.instanceId === second.id,
  );
  assert.deepEqual(Object.values(group.table.elements)[0].target, target(second));
  assert.deepEqual(applied.layout.interface.pages[0].elements['#1'], layout.interface.pages[0].elements['#1']);
  const request = {
    revision: configured.revision,
    layoutRevision: applied.layoutRevision,
    vst3Name: 'Atelier instances',
  };
  const exported = await invoke('postModelsByIdExport', { id }, request);
  assert.equal(exported.format, 'scmixer.mixer.v3');
  assert.deepEqual(exported.graph, before.portable);
  assert.deepEqual(exported.layout, applied.layout);
  assert.deepEqual(
    exported.hostInterface.filter((p) => p.automatable).map((p) => p.identity),
    [identity(exposed)],
  );
  assert.ok(exported.hostInterface.some((p) => p.identity === identity(target(first)) && !p.automatable));
  assert.ok(exported.hostInterface.some((p) => p.identity === identity(target(second)) && !p.automatable));
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'atelier-vst3-'));
  t.after(() => fs.rmSync(directory, { recursive: true, force: true }));
  const description = path.join(directory, 'export.json');
  fs.writeFileSync(description, JSON.stringify(exported));
  // The actual VST3 generator accepts the exact description returned via Swagger.
  execFileSync(process.execPath, ['vst3/generator/check.mjs', description, exported.modelName], { cwd: root });
  const realFetch = globalThis.fetch;
  let sent;
  globalThis.fetch = (url, options) => {
    if (!String(url).startsWith('https://api.github.com/')) return realFetch(url, options);
    sent = JSON.parse(options.body);
    return Promise.resolve(new Response(null, { status: 204 }));
  };
  try {
    const target = { repository: 'timox/SCMixer', ref: 'main' };
    await invoke('putGithub', {}, { ...target, token: 'test_token' });
    await invoke('postModelsByIdBuild', { id }, { ...request, target }, 202);
    assert.deepEqual(JSON.parse(gunzipSync(Buffer.from(sent.inputs.model.slice(13), 'base64'))), exported);
  } finally {
    globalThis.fetch = realFetch;
  }
  t.diagnostic(
    'Circuit, maquette, révisions et slots exacts remis au workflow VST3 : ' + JSON.stringify(exported.model),
  );
});

test('Swagger : une maquette explicite standalone conserve les ports et ne crée pas d’interface VST3', async (t) => {
  const h = await startHarness({
    running: false,
    engineOptions: {
      timoxVasio: {
        ...fakeTimoxVasio(),
        physicalOutputs: async () => ({ driverId: 'drv', driverName: 'Interface', pairs: [], channels: [7, 8] }),
      },
    },
  });
  t.after(() => h.close());
  const { invoke } = await swaggerClient(h.base);
  const source = await invoke('postSources', {}, { firstChannel: 5, width: 2 }, 201);
  let circuit = await invoke(
    'createCircuit',
    {},
    {
      name: 'Standalone instances',
      template: 'standaloneCircuit',
      draft: true,
      sourceId: source.id,
      outputPorts: [{ firstChannel: 7, width: 2 }],
    },
    201,
  );
  const id = circuit.id;
  circuit = await invoke(
    'insertCircuitComponent',
    { id },
    {
      revision: circuit.revision,
      type: 'effect',
      selection: 'faust.lowend',
      after: { objectId: circuit.processingGraph.routing[0].id, portId: 'out' },
    },
    201,
  );
  const model = await invoke('getModelsById', { id });
  const { instanceId, parameterId } = model.publicInterface.availableParameters.find((p) => p.type === 'number');
  const layout = {
    interface: {
      presentationMode: 'explicit',
      pages: {
        0: {
          columns: 2,
          cells: { '#1': 0 },
          elements: { '#1': { kind: 'control', render: 'fader', target: { instanceId, parameterId } } },
        },
      },
    },
  };
  const saved = await invoke(
    'putModelsByIdLayout',
    { id },
    {
      revision: circuit.revision,
      layoutRevision: model.maquette.layoutRevision,
      layout,
      icon: '',
    },
  );
  const exported = await invoke(
    'postModelsByIdExport',
    { id },
    {
      revision: circuit.revision,
      layoutRevision: saved.layoutRevision,
    },
  );
  assert.equal(exported.hostInterface, undefined);
  assert.deepEqual(exported.graph, model.portable);
  assert.deepEqual(exported.layout, layout);
  assert.deepEqual(exported.parameterSlots, model.parameterSlots);
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'atelier-standalone-'));
  t.after(() => fs.rmSync(directory, { recursive: true, force: true }));
  // The standalone generator calls the common layout validator and embeds
  // these slots in its native model, without introducing a second layout.
  execFileSync(
    'python',
    [
      '-B',
      '-X',
      'utf8',
      '-c',
      'import sys,json; from pathlib import Path; sys.path.insert(0,"experiments/qt-faust/portable"); import profile_data; profile_data.generate(sys.stdin.read(),Path(sys.argv[1]),require_export=True)',
      directory,
    ],
    { cwd: root, input: JSON.stringify(exported) },
  );
  const generated = JSON.parse(fs.readFileSync(path.join(directory, 'model.json'), 'utf8'));
  assert.deepEqual(generated.parameterSlots, exported.parameterSlots);
  assert.deepEqual(generated.layout, exported.layout);
  assert.deepEqual(generated.graph, exported.graph);
  t.diagnostic(
    'Standalone : même plan, mêmes ports, même maquette et slots exacts : ' + JSON.stringify(exported.model),
  );
});
