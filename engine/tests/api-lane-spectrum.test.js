import test from 'node:test';
import assert from 'node:assert/strict';
import { once } from 'node:events';
import { WebSocket } from 'ws';
import { laneSpectrumCode } from '../src/sc/commands.js';
import { laneSplitterCode } from '../src/sc/lane-splitters.js';
import { startHarness } from './helpers/api-harness.js';
import { ANALYZER_BANDS_HZ } from '../src/contract/analyzer.js';

const spectrumCommands = (h) =>
  h.langs
    .at(-1)
    .commands()
    .filter((code) => code.includes('~mxLaneSpectrumSet.('));

/** Prochain événement laneSpectrum du canal d'état, ou null après `ms`. */
function nextSpectrum(ws, ms = 300, type = 'laneSpectrum') {
  return new Promise((resolve) => {
    const timer = setTimeout(() => {
      ws.off('message', onMessage);
      resolve(null);
    }, ms);
    function onMessage(data) {
      const event = JSON.parse(data);
      if (event.type !== type) return;
      clearTimeout(timer);
      ws.off('message', onMessage);
      resolve(event.data);
    }
    ws.on('message', onMessage);
  });
}

test('spectre de couloir : ensemble demandé, relais filtré, reconstruction après mutation et arrêt', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.call('POST', '/api/sources', { firstChannel: 1, width: 2 });
  const lanes = (await h.call('GET', '/api/lanes')).body;
  const source = lanes.find((l) => l.kind === 'source');
  const master = lanes.find((l) => l.outputId === 'master');

  const initial = await h.call('GET', '/api/lanes/spectrum');
  assert.deepEqual(initial.body, { points: [], unplaced: [], bandsHz: [...ANALYZER_BANDS_HZ], rateHz: 15 });
  assert.equal((await h.call('PUT', '/api/lanes/spectrum', { points: 'x' })).status, 400);
  assert.equal((await h.call('PUT', '/api/lanes/spectrum', { points: ['absent'] })).status, 404);
  // Rien à arrêter : aucune commande envoyée à sclang.
  assert.equal((await h.call('PUT', '/api/lanes/spectrum', { points: [] })).status, 200);
  assert.equal(spectrumCommands(h).length, 0);

  const ws = new WebSocket(`ws://127.0.0.1:${h.port}/api/ws`);
  t.after(() => ws.terminate());
  await once(ws, 'message');
  const values = Array(31).fill(0.01);
  const relay = (laneId) =>
    h.langs.at(-1).listener.emit('message', { address: '/mx/lane-spectrum', args: [laneId, ...values] });

  const pending = nextSpectrum(ws);
  relay(source.id);
  assert.equal(await pending, null, 'aucun événement avant la demande');

  const started = await h.call('PUT', '/api/lanes/spectrum', { points: [source.id, master.id, source.id] });
  assert.equal(started.status, 200, JSON.stringify(started.body));
  assert.deepEqual(started.body.points, [source.id, master.id]);
  const [command] = spectrumCommands(h);
  assert.ok(command.includes('r.asString'));
  assert.ok(command.includes(`["${source.id}","source","${source.sourceId}",nil]`));
  assert.ok(command.includes(`["${master.id}","output","master",nil]`));

  const received = nextSpectrum(ws, 2000);
  relay(source.id);
  const event = await received;
  assert.equal(event.laneId, source.id);
  assert.equal(event.point, source.id);
  assert.equal(event.after, null);
  assert.equal(event.bands.length, 31);
  assert.equal(event.bands[0], -40);
  const ignored = nextSpectrum(ws);
  relay('other-lane');
  assert.equal(await ignored, null, 'un couloir non demandé est filtré');

  // Le nom n'a aucun effet sur le nœud de mix, les destinations ou les points de mesure.
  const count = h.langs.at(-1).commands().length;
  const renamed = await h.call('PATCH', `/api/lanes/${source.id}`, {
    name: 'Source renommée',
    revision: source.revision,
  });
  assert.equal(renamed.status, 200);
  assert.equal(renamed.body.lane.name, 'Source renommée');
  assert.equal(h.langs.at(-1).commands().length, count);
  assert.deepEqual((await h.call('GET', '/api/lanes/spectrum')).body.points, [source.id, master.id]);

  // Une mutation des couloirs reconstruit les nœuds d'analyse dans la même commande.
  const before = spectrumCommands(h).length;
  const muted = await h.call('PATCH', `/api/lanes/${source.id}/monitor`, {
    revision: renamed.body.lane.revision,
    mute: true,
  });
  assert.equal(muted.status, 200, JSON.stringify(muted.body));
  const refreshed = spectrumCommands(h);
  assert.equal(refreshed.length, before + 1);
  assert.match(refreshed.at(-1), /~mxLaneSpectrumSet\.\(\[\[/);
  assert.ok(refreshed.at(-1).includes(source.id));
  assert.doesNotMatch(refreshed.at(-1), /~mxLinkNativeMeters/);

  // Point après une étape : nœud fixe désigné par son symbole, événement relayé avec le point.
  const mix = source.steps.find((st) => st.stage === 'mix');
  const point = `${source.id}@${mix.id}`;
  const afterMix = await h.call('PUT', '/api/lanes/spectrum', { points: [point] });
  assert.equal(afterMix.status, 200, JSON.stringify(afterMix.body));
  assert.deepEqual(afterMix.body.points, [point]);
  assert.ok(spectrumCommands(h).at(-1).includes(`["${point}","source","${source.sourceId}",\\mix]`));
  const atPoint = nextSpectrum(ws, 2000);
  relay(point);
  const pointEvent = await atPoint;
  assert.deepEqual([pointEvent.laneId, pointEvent.after, pointEvent.point], [source.id, mix.id, point]);
  const measured = nextSpectrum(ws, 2000);
  const listener = h.langs.at(-1).listener;
  listener.emit('message', { address: '/mx/lane-loudness', args: [point, 10, 31, 0.01, 0.1] });
  listener.emit('message', {
    address: '/mx/lane-spectrum',
    args: [point, ...Array(31).fill(0), 0.4, 0.01, 2, 0.1, 0.4, -1, 0.45, 0.1, 0.1],
  });
  const metrics = await measured;
  assert.equal(metrics.invalidSignal, true);
  assert.deepEqual(metrics.stereoRms, [0.1, 0.1]);
  assert.equal(metrics.integratedLufs, -20.691);
  assert.equal(metrics.shortLufs, -10.691);
  // Une reconstruction doit conserver le point complet, pas seulement les fins de couloirs.
  const unmuted = await h.call('PATCH', `/api/lanes/${source.id}/monitor`, {
    revision: muted.body.lane.revision,
    mute: false,
  });
  assert.equal(unmuted.status, 200);
  assert.deepEqual((await h.call('GET', '/api/lanes/spectrum')).body.points, [point]);
  assert.ok(spectrumCommands(h).at(-1).includes(point));
  assert.ok(spectrumCommands(h).at(-1).includes('r.asString'));
  const resumed = nextSpectrum(ws, 2000);
  relay(point);
  assert.equal((await resumed)?.point, point);
  // Étape absente du moteur (couloir vide) ou inconnue : refus.
  const eq = source.steps.find((st) => st.stage === 'eq');
  assert.equal((await h.call('PUT', '/api/lanes/spectrum', { points: [`${source.id}@${eq.id}`] })).status, 400);
  assert.equal((await h.call('PUT', '/api/lanes/spectrum', { points: [`${source.id}@absente`] })).status, 400);

  const stopped = await h.call('PUT', '/api/lanes/spectrum', { points: [] });
  assert.deepEqual(stopped.body.points, []);
  assert.ok(spectrumCommands(h).at(-1).includes('~mxLaneSpectrumSet.([],['));
  const after = nextSpectrum(ws);
  relay(source.id);
  assert.equal(await after, null, 'plus d’événement après l’arrêt');
});

test('spectre de couloir : couloirs sans graphe signalés, échec sclang en 502, moteur arrêté en 409', async (t) => {
  let reply = 'ok|lane-x';
  const h = await startHarness({
    lang: { reply: (code) => (code.includes('~mxLaneSpectrumSet.(') ? reply : undefined) },
  });
  t.after(() => h.close());
  const master = (await h.call('GET', '/api/lanes')).body.find((l) => l.outputId === 'master');
  const placed = await h.call('PUT', '/api/lanes/spectrum', { points: [master.id] });
  assert.deepEqual(placed.body.unplaced, ['lane-x']);
  reply = 'failed|Analyse de couloir non chargée';
  const failed = await h.call('PUT', '/api/lanes/spectrum', { points: [master.id] });
  assert.equal(failed.status, 502);
  assert.match(failed.body.error.message, /non chargée/);
  assert.deepEqual((await h.call('GET', '/api/lanes/spectrum')).body.points, []);
  await h.engine.stop();
  assert.equal((await h.call('PUT', '/api/lanes/spectrum', { points: [master.id] })).status, 409);
  assert.equal((await h.call('PUT', '/api/lanes/spectrum', { points: [] })).status, 200);
});

test('spectre : les deux abonnés reçoivent les points non posés puis leur effacement', async (t) => {
  let reply = 'ok|';
  const h = await startHarness({
    lang: { reply: (code) => (code.includes('~mxLaneSpectrumSet.(') ? reply : undefined) },
  });
  t.after(() => h.close());
  const master = (await h.call('GET', '/api/lanes')).body.find((l) => l.outputId === 'master');
  const clients = [1, 2].map(() => new WebSocket(`ws://127.0.0.1:${h.port}/api/ws`));
  t.after(() => clients.forEach((ws) => ws.terminate()));
  await Promise.all(clients.map((ws) => once(ws, 'message')));
  for (const points of [[master.id], []]) {
    reply = 'ok|' + points.join(',');
    const events = clients.map((ws) => nextSpectrum(ws, 2000, 'laneSpectrumPlacement'));
    const result = await h.call('PUT', '/api/lanes/spectrum', { points });
    assert.equal(result.status, 200);
    for (const data of await Promise.all(events))
      assert.deepEqual(data, { unplaced: points, bandsHz: [...ANALYZER_BANDS_HZ] });
  }
  // Ouverture/retrait VST : même canal de placement, y compris le refus terminal.
  reply = 'ok|';
  const accepted = clients.map((ws) => nextSpectrum(ws, 2000, 'laneSpectrumPlacement'));
  assert.equal((await h.call('PUT', '/api/lanes/spectrum', { points: [master.id] })).status, 200);
  await Promise.all(accepted);
  const listener = h.langs.at(-1).listener;
  const before = spectrumCommands(h).length;
  const refreshed = clients.map((ws) => nextSpectrum(ws, 2000, 'laneSpectrumPlacement'));
  listener.emit('message', { address: '/mx/lane-spectrum-placement', args: ['ok|' + master.id] });
  for (const data of await Promise.all(refreshed))
    assert.deepEqual(data, { unplaced: [master.id], bandsHz: [...ANALYZER_BANDS_HZ] });
  const refused = clients.map((ws) => nextSpectrum(ws, 2000, 'laneSpectrumPlacement'));
  const error = 'Analyse de couloir non chargée';
  listener.emit('message', { address: '/mx/lane-spectrum-placement', args: ['failed|' + error] });
  for (const data of await Promise.all(refused))
    assert.deepEqual(data, { unplaced: [], bandsHz: [...ANALYZER_BANDS_HZ], error });
  assert.deepEqual((await h.call('GET', '/api/lanes/spectrum')).body.points, []);
  assert.equal(spectrumCommands(h).length, before, 'le refus ne déclenche aucune commande');
});

test('spectre : entrées, copies contournées et dernière somme de trois bandes', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.sourceWithStages({ firstChannel: 1, width: 2 });
  const lane = (await h.call('GET', '/api/lanes')).body.find((l) => l.kind === 'source');
  const input = lane.steps.find((s) => s.stage === 'input');
  const points = [lane.id + '@entry', lane.id + '@' + input.id];
  const response = await h.call('PUT', '/api/lanes/spectrum', { points });
  assert.equal(response.status, 200);
  assert.deepEqual(response.body.points, points);
  const command = spectrumCommands(h).at(-1);
  assert.ok(command.includes('["' + points[0] + '","source","src-1",\\laneEntry]'));
  assert.ok(command.includes('["' + points[1] + '","source","src-1",\\input]'));

  const bands = ['low', 'mid', 'high'].map((id, i) => ({
    laneId: id,
    fromHz: [0, 200, 2000][i],
    toHz: [200, 2000, 24000][i],
  }));
  const split = { type: 'splitter', id: 'split', bands };
  const copy = { type: 'processing', stage: 'laneClip', id: 'copy', custom: true, bypass: true };
  const bus = {
    id: 'bus',
    kind: 'bus',
    width: 2,
    steps: [split, { type: 'sum', id: 'sum', splitterId: 'split' }, copy],
  };
  const session = {
    lanes: [
      bus,
      ...bands.map(({ laneId }) => ({
        id: laneId,
        kind: 'band',
        splitterId: 'split',
        steps: laneId === 'mid' ? [{ ...copy, id: 'test' }] : [],
      })),
    ],
  };
  const program = laneSplitterCode(session);
  assert.equal(program.match(/sumId: "sum"/g)?.length, 1);
  assert.ok(program.lastIndexOf('kind: "laneSum"') < program.indexOf('sumId: "sum"'));
  const check = () => laneSpectrumCode(session, ['mid@test', 'bus@sum', 'bus@copy']);
  assert.ok(check().includes('["mid@test","band","mid",\\laneEntry]'));
  assert.ok(check().includes('["bus@copy","bus","bus","sum"]'));
  split.bypass = true;
  assert.ok(check().includes('["bus@sum","bus","bus",\\laneEntry]'));
  assert.ok(check().includes('["bus@copy","bus","bus",\\laneEntry]'));
});

test('quatre canaux : isoler deux paires au même point et régler un traitement indépendamment', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.sourceWithStages({
    inputs: [
      { first: 3, width: 2 },
      { first: 1, width: 2 },
    ],
  });
  const lane = (await h.call('GET', '/api/lanes')).body.find((l) => l.kind === 'source');
  const step = lane.steps.find((s) => s.stage === 'smoothing');
  assert.equal(step.canRouteChannels, true);
  const point = lane.id + '@' + step.id;
  const probes = (...points) => h.call('PUT', '/api/lanes/spectrum', { points });
  assert.equal((await probes(point + '#4:2')).status, 400);
  const pair = await probes(point + '#1:2', point + '#3:2', point + '#4:1');
  assert.equal(pair.status, 200);
  const code = spectrumCommands(h).at(-1);
  for (const range of ['0,2', '2,2', '3,1']) assert.ok(code.includes('\\smoothing,' + range + ']'));
  const patch = (channels, id = step.id) => h.call('PATCH', '/api/lanes/' + lane.id + '/steps/' + id, { channels });
  const channels = { first: 3, width: 2 };
  assert.equal((await patch({ first: 4, width: 2 })).status, 400);
  assert.equal((await patch(channels, lane.steps.find((s) => s.stage === 'mix').id)).status, 400);
  const selected = await patch(channels);
  assert.equal(selected.status, 200, JSON.stringify(selected.body));
  assert.deepEqual(selected.body.lane.steps.find((s) => s.id === step.id).channels, channels);
  assert.match(spectrumCommands(h).at(-1), /mxFirst: 2, mxCount: 2/);
  const cleared = await patch(null);
  assert.equal(cleared.status, 200);
  assert.equal(cleared.body.lane.steps.find((s) => s.id === step.id).channels, undefined);
  assert.match(spectrumCommands(h).at(-1), /mxFirst: 0, mxCount: 256/);
});
