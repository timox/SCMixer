import test from 'node:test';
import assert from 'node:assert/strict';
import { once, on } from 'node:events';
import { WebSocket } from 'ws';
import { startHarness } from './helpers/api-harness.js';

test('déplacer les deux traitements, restaurer au démarrage et annuler par identifiant', async t => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.call('POST', '/api/sources', {firstChannel:1, width:2});
  const lane = (await h.call('GET', '/api/lanes')).body.find(l => l.kind === 'source');
  const byStage = Object.fromEntries(lane.steps.map(step => [step.stage, step.id]));
  const path = '/api/lanes/' + lane.id + '/steps/';
  const move = (stage, after) => h.call('PATCH', path + byStage[stage], {after});
  assert.ok(lane.moveTargets[byStage.smoothing].includes(byStage.eq));
  assert.deepEqual(lane.moveTargets[byStage.eq], []);
  assert.ok(!lane.moveTargets[byStage.smoothing].includes(byStage.mix));
  const first = await move('smoothing', byStage.eq);
  const stale = await h.call('PATCH', path + byStage.smoothing, {after:byStage.input, revision:lane.revision});
  assert.equal(stale.body.error.code, 'LANE_CHANGED');
  assert.equal(first.status, 200);
  assert.deepEqual(first.body.inverse, {after:byStage.input});
  const second = await move('inputCompressor', byStage.smoothing);
  assert.equal(second.status, 200);
  assert.deepEqual(second.body.lane.steps.slice(0,4).map(s => s.stage), ['input','eq','smoothing','inputCompressor']);
  const graph = await h.call('GET', '/api/sources/' + lane.sourceId + '/processing-graph');
  assert.deepEqual(graph.body.map(s => s.stage), second.body.lane.steps.map(s => s.stage));
  const preset = (await h.call('POST', '/api/presets', {name:'Ordre modifié'})).body;
  await h.engine.restart();
  assert.match(h.langs.at(-1).commands().join('\n'), /~mxOrderSource/);
  h.lang.reject = () => { h.lang.reject = null; return 'Refus audio'; };
  assert.ok((await move('smoothing', byStage.input)).status >= 400);
  assert.deepEqual((await h.call('GET','/api/lanes/' + lane.id)).body, second.body.lane);
  h.lang.reject = null;
  assert.equal(h.engine.state().status, 'running');
  assert.equal((await move('inputCompressor', second.body.inverse.after)).status, 200);
  const undone = await move('smoothing', first.body.inverse.after);
  assert.deepEqual(undone.body.lane.steps, lane.steps);
  assert.equal((await h.call('POST', '/api/presets/' + preset.id + '/apply')).status, 200);
  assert.deepEqual((await h.call('GET', '/api/lanes/' + lane.id)).body.steps, second.body.lane.steps);
});

test('destination physique par couloir, annulation et refus sans publication', async t => {
  const h = await startHarness();
  t.after(() => h.close());
  const limits = await h.call('GET', '/api/lanes/limits');
  assert.equal(limits.status, 200);
  assert.deepEqual(limits.body, { minBands:2, maxBands:6, maxDepth:2, minDestinations:1,
    sumRequired:true, cyclesAllowed:false });
  const lane = (await h.call('GET', '/api/lanes')).body.find(l => l.outputId === 'master');
  const path = '/api/lanes/' + lane.id + '/destinations';
  const changes = [];
  h.engine.on('lanes.changed', data => changes.push(data));
  const requested = [{kind:'physical', firstChannel:lane.destinations[0].firstChannel === 5 ? 7 : 5, width:2}];
  const applied = await h.call('PUT', path, requested);
  assert.equal(applied.status, 200);
  assert.deepEqual(applied.body.lane.destinations, requested);
  assert.deepEqual(applied.body.inverse, lane.destinations);
  const undone = await h.call('PUT', path, applied.body.inverse);
  assert.deepEqual(undone.body.lane.destinations, lane.destinations);
  assert.equal((await h.call('PUT', path, [])).body.error.code, 'NO_DESTINATION');
  h.lang.reject = () => 'Refus audio';
  assert.ok((await h.call('PUT', path, requested)).status >= 400);
  assert.deepEqual((await h.call('GET', '/api/lanes/' + lane.id)).body, undone.body.lane);
  assert.equal(changes.length, 2);
});

test('les couloirs restent lisibles moteur arrêté et un identifiant inconnu renvoie 404', async t => {
  const h = await startHarness();
  t.after(() => h.close());
  assert.equal((await h.call('POST', '/api/sources', {name:'A', firstChannel:1, width:2})).status, 201);
  await h.engine.stop();
  const {status, body} = await h.call('GET', '/api/lanes');
  assert.equal(status, 200);
  assert.deepEqual(body.map(lane => lane.outputId).filter(Boolean).sort(), ['cue', 'master']);
  assert.ok(body.some(lane => lane.kind === 'source'));
  for (const lane of body) {
    const detail = await h.call('GET', '/api/lanes/' + encodeURIComponent(lane.id));
    assert.deepEqual(detail.body, lane);
  }
  const unknown = await h.call('GET', '/api/lanes/inconnu');
  assert.equal(unknown.status, 404);
  assert.equal(unknown.body.error.code, 'NOT_FOUND');
});

test('la commande historique publie la révision confirmée sur le WebSocket, sans doublon ni événement sur refus', async t => {
  const h = await startHarness();
  t.after(() => h.close());
  const ws = new WebSocket('ws://127.0.0.1:' + h.port + '/api/ws');
  const first = once(ws, 'message', {signal: AbortSignal.timeout(3000)});
  await first;
  const changes = [];
  h.engine.on('lanes.changed', data => changes.push(data));
  const lane = (await h.call('GET','/api/lanes')).body.find(lane => lane.outputId === 'master');
  const route = '/api/outputs/master/eq';
  const low = lane.steps.find(step => step.stage === 'eq').settings.low === 0.125 ? 0.25 : 0.125;
  const events = on(ws, 'message', {signal: AbortSignal.timeout(3000)});
  const publication = async () => {
    for await (const [raw] of events) {
      const message = JSON.parse(raw);
      if (message.type === 'lanes.changed') return message.data;
    }
  };
  assert.equal((await h.call('PATCH',route,{low})).status,200);
  assert.deepEqual(await publication(), {laneId: lane.id, revision: lane.revision + 1});
  const updated = (await h.call('GET', '/api/lanes/' + lane.id)).body;
  assert.equal(updated.steps.find(step => step.stage === 'eq').settings.low,low);
  assert.deepEqual(changes,[{laneId:lane.id,revision:lane.revision+1}]);
  assert.equal((await h.call('PATCH',route,{low})).status,200);
  assert.ok((await h.call('PATCH',route,{low: 900})).status >= 400);
  h.lang.reject = () => 'Refus audio';
  assert.ok((await h.call('PATCH',route,{low:0.75})).status >= 400);
  h.lang.reject = null;
  assert.deepEqual((await h.call('GET','/api/lanes/' + lane.id)).body,updated);
  assert.equal(changes.length,1);
});

test('retirer une source publie la dernière révision plus un et retire son couloir', async t => {
  const h = await startHarness();
  t.after(() => h.close());
  assert.equal((await h.call('POST', '/api/sources', {name:'A', firstChannel:1, width:2})).status, 201);
  const source = (await h.call('GET','/api/lanes')).body.find(lane => lane.kind === 'source');
  const events = [];
  h.engine.on('lanes.changed', data => events.push(data));
  assert.equal((await h.call('DELETE','/api/sources/' + source.sourceId)).status,204);
  assert.deepEqual(events,[{laneId:source.id,revision:source.revision+1}]);
  assert.equal((await h.call('GET','/api/lanes/' + source.id)).status,404);
});
