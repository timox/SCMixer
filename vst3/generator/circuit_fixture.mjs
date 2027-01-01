// Run from the pinned SCMixer checkout. Exercise the same HTTP operations as
// the chain editor and Studio, then pass the compact export through stage.py.
import { readFileSync, writeFileSync, mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { resolve } from 'node:path';
import { spawnSync } from 'node:child_process';
import { pathToFileURL, fileURLToPath } from 'node:url';
import assert from 'node:assert/strict';
const load = name => import(pathToFileURL(resolve('engine', name + '.js')));
const { startHarness } = await load('tests/helpers/api-harness');
const { compactModel } = await load('src/session/portable-build');
const modelName = 'CI Stereo Circuit';
const h = await startHarness();
const temp = mkdtempSync(resolve(tmpdir(), 'scmixer-circuit-'));
try {
  const request = async (method, url, data, expected = 200) => {
    const { status, body } = await h.call(method, url, data);
    assert.equal(status, expected, JSON.stringify(body).slice(0, 500));
    return body;
  };
  const { id } = await request('POST', '/api/presets', { name: modelName, template: 'vst3Circuit' }, 201);
  const lane = (method, suffix, data, expected) =>
    request(method, '/api/lanes' + suffix + '?model=' + id, data, expected);
  const [entry, exit] = await lane('GET', '');
  const send = laneId => ({
    kind: 'lane', laneId, levelDb: 0, mute: false,
    channelMap: [{ from: 1, to: 1 }, { from: 2, to: 2 }],
  });
  const transit = (name, next) => lane('POST', '', { name, width: 2, destinations: [send(next.id)] }, 201);
  const b = await transit('Compression', exit);
  const a = await transit('Low End', b);
  await lane('PUT', '/' + entry.id + '/destinations', { revision: entry.revision, destinations: [send(a.id)] });
  const insert = async (bus, selection) => {
    const offer = bus.library.find(item => item.selection === selection);
    assert.ok(offer, selection);
    const { lane: updated } = await lane('POST', '/' + bus.id + '/steps', {
      revision: bus.revision, type: offer.type, selection: offer.selection,
    });
    return updated;
  };
  const low = await insert(a, 'faust.lowend');
  const step = '/' + low.id + '/steps/' + low.steps[0].id;
  const edited = await lane('PATCH', step, { revision: low.revision, values: { mix: 75 } });
  await lane('PATCH', step, {
    revision: edited.lane.revision,
    modulation: [{ source: 'envelope', parameter: 'mix', attackMs: 10, releaseMs: 100, depth: -60 }],
  });
  const catalog = await request('GET', '/api/parameters');
  const compression = await insert(b, catalog.source.inputCompressor.vst3Effect.variantId);
  // Preserve the existing short-block render oracle; the additional native
  // limiter is initially bypassed and qualified separately by host_render.
  const limiter = await insert(compression, 'scvst.direct.limiteur-de-cretes');
  const limiterStep = limiter.steps.at(-1);
  await lane('PATCH', '/' + limiter.id + '/steps/' + limiterStep.id,
    { revision: limiter.revision, bypass: true });
  // Exercise the new contract through the editor, without rewriting the export.
  const bus = await lane('GET', '/' + a.id);
  const route = '/' + bus.id + '/steps';
  const added = await lane('POST', route, {
    type: 'selector', mode: 'wetDry', pointB: 'entry',
    after: bus.steps[0].id, revision: bus.revision,
  });
  const wet = added.lane.steps.at(-1);
  assert.equal(wet.wetPct, 100);
  await lane('PATCH', route + '/' + wet.id, {
    revision: added.lane.revision, settings: { wetPct: 37 },
  });
  const path = '/api/models/' + id;
  const current = await request('GET', path + '/circuit');
  assert.equal(current.publicInterface.status, 'pending-selection');
  await request('PUT', path + '/circuit/public-interface', {
    revision: current.revision,
    parameters: [{ instanceId: low.steps[0].id, parameterId: 'mix' },
                 { instanceId: wet.id, parameterId: 'wetPct' }],
  });
  const model = await request('GET', path);
  assert.equal(model.circuit, true);
  // Qualify the actual explicit Studio in the native generator, not only
  // the JSON schema. The same API-selected two parameters remain automatable;
  // the editor presents mix and another non-host parameter, not Wet/Dry.
  const instanceId = low.steps[0].id;
  const nonHost = model.publicInterface.availableParameters.find(
    p => p.instanceId === instanceId && p.type === 'number' && p.parameterId !== 'mix');
  assert.ok(nonHost);
  const layout = { interface: {
    presentationMode: 'explicit',
    pages: { 0: {
      columns: 4, cells: { '#1': 0, '#4': 1 },
      elements: {
        '#1': { kind: 'group', instanceId, label: 'Low End', table: {
          columns: 2, cells: { '#2': 0, '#3': 1 },
          elements: {
            '#2': { kind: 'control', target: { instanceId, parameterId: 'mix' }, render: 'knob' },
            '#3': { kind: 'control', target: { instanceId, parameterId: nonHost.parameterId }, render: 'fader' },
          },
        } },
        '#4': { kind: 'meter', laneId: exit.id, at: 'end', shape: 'peak' },
      },
    } },
  } };
  const { revision, layoutRevision } = await request('PUT', path + '/layout', { ...model.maquette, layout });
  const exported = await request('POST', path + '/export', { revision, layoutRevision, vst3Name: modelName });
  assert.deepEqual(exported.layout, layout);
  assert.equal(exported.graph.host.sidechain.width, 2);
  assert.deepEqual(new Set(exported.hostInterface.filter(p => p.automatable).map(p => p.identity)),
    new Set([JSON.stringify([low.steps[0].id, 'mix']), JSON.stringify([wet.id, 'wetPct'])]));
  assert.deepEqual(exported.graph.order, [entry.id, a.id, b.id, exit.id]);
  assert.deepEqual(exported.graph, model.portable);
  assert.equal(exported.hostContent.lanes.find(l => l.id === a.id).steps.find(s => s.id === wet.id).wetPct, 37);
  assert.deepEqual(exported.graph.lanes.flatMap(l => l.ops).find(op => op.id === wet.id).args, { wetPct: 37 });
  const event = resolve(temp, 'event.json');
  writeFileSync(event, JSON.stringify({ inputs: { model: compactModel(exported) } }));
  const result = spawnSync('python', [fileURLToPath(new URL('stage.py', import.meta.url))], {
    env: { ...process.env, GITHUB_EVENT_PATH: event, MODEL_NAME: modelName }, encoding: 'utf8',
  });
  assert.ifError(result.error);
  assert.equal(result.status, 0, result.stderr);
  assert.deepEqual(JSON.parse(readFileSync(resolve(process.argv[2], modelName, 'model.json'))), exported);
} finally {
  await h.close();
  rmSync(temp, { recursive: true, force: true });
}
