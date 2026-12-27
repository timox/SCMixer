import { WindowsAudio } from '../src/runtime/asio.js';
import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import test from 'node:test';
import assert from 'node:assert/strict';
import { WebSocket } from 'ws';
import { startHarness } from './helpers/api-harness.js';
import { defaultSourceProcessing, defaultOutput } from '../src/contract/schemas.js';

function collect(ws) {
  const messages = [];
  ws.on('message', (raw) => messages.push(JSON.parse(String(raw))));
  return messages;
}
const until = async (fn) => {
  for (let i = 0; i < 100 && !fn(); i += 1) await new Promise((r) => setTimeout(r, 20));
};

test('cycle de vie : start, stop, restart renvoient EngineState', async (t) => {
  const h = await startHarness({ running: false });
  t.after(() => h.close());
  assert.equal((await h.call('GET', '/api/engine')).body.status, 'stopped');
  const s = await h.call('POST', '/api/engine/start');
  assert.equal(s.status, 200);
  assert.equal(s.body.status, 'running');
  assert.equal((await h.call('POST', '/api/engine/restart')).body.status, 'running');
  assert.equal((await h.call('POST', '/api/engine/stop')).body.status, 'stopped');
});

test('GET /api/state', async (t) => {
  const h = await startHarness({ running: false });
  t.after(() => h.close());
  const { body } = await h.call('GET', '/api/state');
  assert.deepEqual(Object.keys(body).sort(), [
    'analyzer',
    'engine',
    'inputDevice',
    'outputChannels',
    'outputDestinations',
    'outputs',
    'recording',
    'sources',
  ]);
  assert.equal(body.engine.status, 'stopped');
  assert.equal(body.engine.audioClock, null);
  assert.deepEqual(body.engine.expectedInputChannels, []);
  assert.equal(body.engine.inputLatencyMs, null);
  assert.equal(body.engine.outputLatencyMs, null);
  assert.deepEqual(body.inputDevice, { inputChannelCount: null, pairAlignment: 'any' });
});

test('synthèse des traitements : distingue les filtres de Master et de Cue après mutation', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.call('POST', '/api/sources', { name: 'Entrée', firstChannel: 9, width: 2 });
  const engine = (await h.call('GET', '/api/engine')).body;
  assert.deepEqual(engine.expectedInputChannels, [9, 10]);
  assert.equal(engine.inputLatencyMs, null);
  assert.equal(engine.outputLatencyMs, null);
  const config = { ...defaultOutput().sideHpf, enabled: true, hz: 423 };
  assert.equal((await h.call('PUT', '/api/outputs/master/sideHpf', config)).status, 200);
  const overview = async () => {
    const response = await h.call('GET', '/api/processing/overview');
    assert.equal(response.status, 200);
    assert.equal(response.body.engineStatus, 'running');
    return response.body.targets;
  };
  const targets = await overview();
  assert.deepEqual(
    targets.map(({ id, firstChannel, width }) => [id, firstChannel, width]),
    [
      ['master', 1, 2],
      ['cue', 3, 2],
      ['src-1', 9, 2],
    ],
  );
  assert.deepEqual(targets[0].stages, (await h.call('GET', '/api/outputs/master/processing-graph')).body);
  assert.equal(targets[0].stages.find(({ stage }) => stage === 'sideHpf').enabled, true);
  assert.equal(targets[1].stages.find(({ stage }) => stage === 'sideHpf').enabled, false);
  assert.equal(targets[2].stages.find(({ stage }) => stage === 'hp').inserted, false);
  await h.call('PUT', '/api/outputs/master/sideHpf', { ...config, enabled: false });
  assert.equal((await overview())[0].stages.find(({ stage }) => stage === 'sideHpf').enabled, false);
});

test('le descripteur d’activation correspond à chaque étage et bande commandables', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.sourceWithStages({ name: 'Entrée', firstChannel: 1, width: 2 });
  const catalog = (await h.call('GET', '/api/parameters')).body;
  const state = (await h.call('GET', '/api/state')).body;
  const source = state.sources[0];
  const sourceBase = `/api/sources/${source.id}/processing`;
  const families = [
    { id: source.id, base: sourceBase, descriptors: catalog.source, settings: source.processing },
    { id: 'master', base: '/api/outputs/master', descriptors: catalog.output, settings: state.outputs.master },
    { id: 'cue', base: '/api/outputs/cue', descriptors: catalog.output, settings: state.outputs.cue },
    {
      id: source.id,
      base: `${sourceBase}/bandCompressor`,
      descriptors: catalog.source.bandCompressor,
      settings: source.processing.bandCompressor,
      parentStage: 'bandCompressor',
    },
  ];
  for (const family of families) {
    for (const [stage, descriptor] of Object.entries(family.descriptors)) {
      if (!descriptor?.state) continue;
      const { field, active } = descriptor.state;
      for (const on of [true, false]) {
        const settings = { ...family.settings[stage], [field]: on ? active : !active };
        if (Object.hasOwn(settings, 'inserted')) settings.inserted = on;
        const path = `${family.base}/${stage}`;
        const saved = await h.call('PUT', path, settings);
        assert.equal(saved.status, 200, path);
        const targets = (await h.call('GET', '/api/processing/overview')).body.targets;
        const target = targets.find(({ id }) => id === family.id);
        const summary = target.stages.find((entry) => entry.stage === (family.parentStage ?? stage));
        assert.equal(summary.enabled, on, path);
      }
      await h.call('PUT', family.base + '/' + stage, family.settings[stage]);
    }
  }
});

test('runtime null et node-tree', async (t) => {
  const h = await startHarness({ running: false });
  t.after(() => h.close());
  const rt = await h.call('GET', '/api/engine/runtime');
  assert.equal(rt.status, 200);
  assert.equal(rt.body, null);
  assert.equal((await h.call('GET', '/api/engine/node-tree')).body.error.code, 'ENGINE_NOT_RUNNING');
  await h.call('POST', '/api/engine/start');
  const tree = await h.call('GET', '/api/engine/node-tree');
  assert.equal(tree.status, 200);
  assert.deepEqual(tree.body, { rootId: 0, nodes: [] });
  assert.match(h.langs[0].commands().at(-1), /'\/g_queryTree', 0, 0\)/);
  assert.equal((await h.call('GET', '/api/engine/node-tree?controls=true')).status, 200);
  assert.match(h.langs[0].commands().at(-1), /'\/g_queryTree', 0, 1\)/);
  assert.equal((await h.call('GET', '/api/engine/node-tree?controls=false')).status, 200);
  assert.match(h.langs[0].commands().at(-1), /'\/g_queryTree', 0, 0\)/);
  const bad = await h.call('GET', '/api/engine/node-tree?controls=oui');
  assert.equal(bad.status, 400);
  assert.equal(bad.body.error.code, 'VALIDATION');
});

test('horloge audio imposée par TimoxVasio : lue dans /api/engine et /api/state', async (t) => {
  const h = await startHarness({ running: false });
  t.after(() => h.close());
  assert.equal((await h.call('GET', '/api/engine')).body.audioClock, null);
  const started = await h.call('POST', '/api/engine/start');
  assert.deepEqual(started.body.audioClock, { sampleRate: 48000, bufferFrames: 2048 });
  assert.deepEqual((await h.call('GET', '/api/state')).body.engine.audioClock, {
    sampleRate: 48000,
    bufferFrames: 2048,
  });
});

test('ancien contrat profil audio : GET et PUT /api/engine/audio-profile répondent 404', async (t) => {
  const h = await startHarness({ running: false });
  t.after(() => h.close());
  const get = await h.call('GET', '/api/engine/audio-profile');
  assert.equal(get.status, 404);
  assert.equal(get.body.error.code, 'NOT_FOUND');
  assert.equal(
    (await h.call('PUT', '/api/engine/audio-profile', { sampleRate: 48000, bufferFrames: 256 })).status,
    404,
  );
});

test('WebSocket : état, catalogue modifié et mesures', async (t) => {
  const h = await startHarness({ running: false });
  t.after(() => h.close());
  const ws = new WebSocket(`ws://127.0.0.1:${h.port}/api/ws`);
  const messages = collect(ws);
  await new Promise((resolve, reject) => {
    ws.once('open', resolve);
    ws.once('error', reject);
  });
  await until(() => messages.length >= 1);
  assert.equal(messages[0].type, 'stateChanged');
  assert.equal(messages[0].data.engine.status, 'stopped');
  assert.equal((await h.call('POST', '/api/engine/start')).status, 200);
  await until(() => messages.some((m) => m.type === 'parametersChanged'));
  const published = messages.filter((m) => m.type === 'parametersChanged');
  assert.equal(published.length, 1);
  assert.deepEqual(published[0].data, (await h.call('GET', '/api/parameters')).body);
  await h.call('POST', '/api/sources', { name: 'A', firstChannel: 1, width: 1 });
  await until(() => messages.some((m) => m.type === 'stateChanged' && m.data.sources[0]?.id === 'src-1'));
  const last = messages.filter((m) => m.type === 'stateChanged').at(-1);
  assert.equal(last.data.sources[0].id, 'src-1');
  h.engine.emit('meter', { type: 'sourceMeter', data: { sourceId: 'src-1', peakDb: -3, rmsDb: -6 } });
  h.engine.emit('runtime', { type: 'engineRuntimeChanged', data: { cpuAvg: 1 } });
  await h.call('POST', '/api/engine/stop');
  await until(() => messages.some((m) => m.type === 'engineStateChanged' && m.data.status === 'stopped'));
  assert.ok(messages.some((m) => m.type === 'sourceMeter' && m.data.sourceId === 'src-1'));
  assert.ok(messages.some((m) => m.type === 'engineRuntimeChanged'));
  // An unrelated status update and a restart with unchanged model availability publish no catalogue.
  const beforeRestart = messages.length;
  assert.equal((await h.call('POST', '/api/engine/start')).status, 200);
  const runningAgain = () =>
    messages.slice(beforeRestart).some((m) => m.type === 'engineStateChanged' && m.data.status === 'running');
  await until(runningAgain);
  assert.ok(runningAgain());
  assert.equal(messages.filter((m) => m.type === 'parametersChanged').length, 1);
  ws.close();
});

test('WebSocket : une page web d’une autre origine est refusée, le client natif et la même origine passent', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const outcome = (path, headers) =>
    new Promise((resolve) => {
      const ws = new WebSocket(`ws://127.0.0.1:${h.port}${path}`, { headers });
      ws.once('open', () => {
        ws.close();
        resolve('open');
      });
      ws.once('unexpected-response', (_, response) => resolve(response.statusCode));
      ws.once('error', () => {});
    });
  for (const path of ['/api/ws', '/api/ws/viz']) {
    assert.equal(await outcome(path, { Origin: 'http://evil.example' }), 403);
    assert.equal(await outcome(path, { Origin: 'http://localhost:1' }), 403);
    assert.equal(await outcome(path, {}), 'open');
    assert.equal(await outcome(path, { Origin: `http://127.0.0.1:${h.port}` }), 'open');
  }
});

test('trame WebSocket invalide : le service survit et les autres clients reçoivent', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const bad = new WebSocket(`ws://127.0.0.1:${h.port}/api/ws`);
  const good = new WebSocket(`ws://127.0.0.1:${h.port}/api/ws`);
  const messages = collect(good);
  bad.on('error', () => {});
  await Promise.all([bad, good].map((w) => new Promise((r) => w.once('open', r))));
  bad._socket.write(Buffer.from([0x83, 0x80, 0, 0, 0, 0])); // opcode réservé
  await new Promise((r) => setTimeout(r, 150));
  await h.call('POST', '/api/sources', { name: 'A', firstChannel: 1, width: 1 });
  await until(() => messages.filter((m) => m.type === 'stateChanged').length >= 2);
  assert.ok(messages.filter((m) => m.type === 'stateChanged').length >= 2);
  good.close();
});

test('erreur interne : message générique sans détail', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  h.engine.runtime = () => {
    throw new Error('secret interne');
  };
  const orig = console.error;
  console.error = () => {};
  const r = await h.call('GET', '/api/engine/runtime');
  console.error = orig;
  assert.equal(r.status, 500);
  assert.equal(r.body.error.code, 'INTERNAL');
  assert.doesNotMatch(r.body.error.message, /secret/);
});

test('journal : lignes de sclang et repères du service, lecture après un numéro, événement engineLog', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const ws = new WebSocket(`ws://127.0.0.1:${h.port}/api/ws`);
  const messages = collect(ws);
  await new Promise((resolve, reject) => {
    ws.once('open', resolve);
    ws.once('error', reject);
  });
  const before = (await h.call('GET', '/api/engine/log')).body;
  assert.ok(before.lines.some((l) => l.stream === 'service' && l.text === 'moteur running'));
  assert.ok(before.lines.some((l) => l.stream === 'stdout' && l.text.startsWith('MX-SIZING ')));
  h.langs[0].output('stdout', 'ligne 1\r\nligne 2\n');
  h.langs[0].output('stderr', 'ERROR: x');
  const after = (await h.call('GET', `/api/engine/log?after=${before.lastSeq}`)).body;
  assert.deepEqual(
    after.lines.map((l) => [l.seq, l.stream, l.text]),
    [
      [before.lastSeq + 1, 'stdout', 'ligne 1'],
      [before.lastSeq + 2, 'stdout', 'ligne 2'],
      [before.lastSeq + 3, 'stderr', 'ERROR: x'],
    ],
  );
  assert.equal(after.lastSeq, before.lastSeq + 3);
  assert.match(after.lines[0].time, /^\d{4}-\d\d-\d\dT/);
  await until(() => messages.filter((m) => m.type === 'engineLog').length >= 3);
  assert.deepEqual(
    messages.filter((m) => m.type === 'engineLog').map((m) => m.data.text),
    ['ligne 1', 'ligne 2', 'ERROR: x'],
  );
  await h.call('POST', '/api/engine/stop');
  const stopped = (await h.call('GET', `/api/engine/log?after=${after.lastSeq}`)).body;
  assert.deepEqual(
    stopped.lines.map((l) => l.text),
    ['moteur stopping', 'moteur stopped'],
  );
  for (const bad of ['-1', 'x', '01']) assert.equal((await h.call('GET', `/api/engine/log?after=${bad}`)).status, 400);
  ws.close();
});

test('RAZ globale : traitements de toutes les sources et des sorties, volumes compris ; sources et canaux gardés', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.sourceWithStages({ name: 'A', firstChannel: 1, width: 2 });
  await h.sourceWithStages({ name: 'B', firstChannel: 3, width: 1 });
  const src = (await h.call('GET', '/api/sources/src-1')).body;
  await h.call('PUT', '/api/sources/src-1/processing/mix', { ...src.processing.mix, volume: 0.2, mute: true });
  await h.call('PUT', '/api/sources/src-2/processing/bandCompressor/low', {
    ...src.processing.bandCompressor.low,
    bypass: false,
  });
  const master = (await h.call('GET', '/api/state')).body.outputs.master;
  await h.call('PUT', '/api/outputs/master/mix', { ...master.mix, volume: 0.1 });
  const r = await h.call('POST', '/api/processing/reset');
  assert.equal(r.status, 200);
  const code = h.langs[0].commands().at(-1);
  assert.match(
    code,
    /~mxSourceApply\.\("src-1", \[[^\]]*\(op: \\set, key: \\mix, controls: \(volume: 1, mute: 0\)\)\]/,
  );
  // Une source remise à zéro redevient une source neuve : ses étages facultatifs quittent scsynth.
  assert.match(code, /~mxSourceApply\.\("src-2", \[\(op: \\free, key: \\smoothing\)/);
  assert.match(code, /\(op: \\free, key: \\dyn\)/);
  assert.match(code, /~mxOutputApply\.\(\\master, \[\(op: \\set, key: \\mix, controls: \(mixVolume: 1\)\)\]/);
  assert.deepEqual(
    r.body.sources.map((s) => [s.id, s.name, s.firstChannel, s.width]),
    [
      ['src-1', 'A', 1, 2],
      ['src-2', 'B', 3, 1],
    ],
  );
  for (const s of r.body.sources) assert.deepEqual(s.processing, defaultSourceProcessing());
  assert.deepEqual(r.body.outputs, { master: defaultOutput(), cue: defaultOutput() });
  const g = await startHarness({ running: false });
  t.after(() => g.close());
  assert.equal((await g.call('POST', '/api/processing/reset')).status, 409);
});
test('panic suspend puis rétablit les sorties et conserve les paramètres', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const session = h.engine.session();
  for (const enabled of [true, false]) {
    const r = await h.call('POST', '/api/processing/panic', { enabled });
    assert.equal(r.status, 200);
    assert.equal(r.body.engine.panic, enabled);
    assert.ok(h.langs[0].commands().at(-1).includes(`~mxOutputGroup.run(${!enabled})`));
    assert.deepEqual(h.engine.session(), session);
  }
  assert.equal((await h.call('POST', '/api/processing/panic', { enabled: 'true' })).status, 400);
});
test('signal-graph : bus et ordre lus au serveur, vide après arrêt', async (t) => {
  let unreadable = false;
  const h = await startHarness({
    lang: {
      reject: (code) => unreadable && code.includes('~mxSignalLane.("cue"') && 'Lecture Cue impossible',
      reply: (code) => {
        if (!code.includes('~mxSignalLane')) return undefined;
        if (code.includes('"src-1"') || code.includes('"src-2"')) {
          const first = code.includes('"src-1"');
          const index = first ? 40 : 50,
            bus = first ? 272 : 274;
          return JSON.stringify([
            index,
            bus,
            2,
            -1,
            first ? 1 : 3,
            [
              [index + 1, 'input', 'mx_in_2', -1, [bus]],
              [index + 2, 'mix', 'mx_mix_2', bus, [264, first ? 266 : 999]],
            ],
          ]);
        }
        const cue = code.includes('"cue"');
        const base = cue ? 23 : 21,
          bus = cue ? 270 : 268,
          sum = cue ? 266 : 264;
        return JSON.stringify([
          11,
          bus,
          2,
          sum,
          cue ? 3 : 1,
          [
            [base, 'reader', 'mx_output_reader', sum, [bus]],
            [base + 1, 'writer', 'mx_output_writer', bus, []],
          ],
        ]);
      },
    },
  });
  t.after(() => h.close());
  for (const firstChannel of [1, 3]) {
    assert.equal((await h.call('POST', '/api/sources', { name: 'Stéréo', firstChannel, width: 2 })).status, 201);
  }
  const { body, status } = await h.call('GET', '/api/signal-graph');
  assert.equal(status, 200);
  assert.equal(body.status, 'running');
  assert.deepEqual(
    body.groups.map((g) => [g.id, g.groupId]),
    [
      ['src-1', 40],
      ['src-2', 50],
      ['master', 11],
      ['cue', 11],
    ],
  );
  assert.deepEqual(
    body.groups[3].lanes.map((l) => [l.id, l.width, l.nodes[0].synthDef]),
    [
      ['266', 2, 'mx_output_reader'],
      ['270', 2, 'mx_output_writer'],
    ],
  );
  assert.deepEqual(
    body.connections.map(({ from, to, busId }) => [from, to, busId]),
    [
      ['41', '42', '272'],
      ['51', '52', '274'],
      ['42', '21', '264'],
      ['52', '21', '264'],
      ['21', '22', '268'],
      ['42', '23', '266'],
      ['23', '24', '270'],
    ],
  );
  unreadable = true;
  const unavailable = { status: 'unavailable', groups: [], connections: [] };
  assert.deepEqual((await h.call('GET', '/api/signal-graph')).body, unavailable);
  await h.call('POST', '/api/engine/stop');
  assert.deepEqual((await h.call('GET', '/api/signal-graph')).body, unavailable);
});

test('signal-graph : le retour VST reçoit le direct et la sortie privée de l’effet', async (t) => {
  const h = await startHarness({
    lang: {
      reply: (code) => {
        if (!code.includes('~mxSignalLane')) return undefined;
        if (code.includes('"src-1"'))
          return JSON.stringify([
            10,
            300,
            2,
            -1,
            1,
            [
              [41, 'input', 'mx_in_2', -1, [300]],
              [42, 'vst', 'mx_vst3_2', 300, [302], 'instance', -1],
              [43, 'vstReturn', 'mx_vst3_return_2', 302, [300], 'instance', 300],
              [44, 'mix', 'mx_mix_2', 300, [264, 266]],
            ],
          ]);
        return JSON.stringify([11, 268, 2, 264, 1, []]);
      },
    },
  });
  t.after(() => h.close());
  await h.call('POST', '/api/sources', { name: 'Stéréo', firstChannel: 1, width: 2 });
  const { body } = await h.call('GET', '/api/signal-graph');
  assert.equal(body.groups[0].lanes[1].nodes[0].kind, 'vst3');
  assert.equal(body.groups[0].lanes[0].nodes[0].stage, 'input');
  assert.deepEqual(
    body.connections.map((e) => [e.from, e.to, e.busId]),
    [
      ['41', '42', '300'],
      ['42', '43', '302'],
      ['41', '43', '300'],
      ['43', '44', '300'],
    ],
  );
});

test('activer une bande de src-2 ne touche ni les autres sources, ni les sorties, ni leurs envois', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.sourceWithStages({ name: 'A', firstChannel: 3, width: 2 });
  await h.sourceWithStages({ name: 'B', firstChannel: 1, width: 2 });
  const lanes = async () => (await h.call('GET', '/api/lanes')).body;
  const before = await lanes();
  const others = (list) => list.filter((l) => l.sourceId !== 'src-2');
  const source = (list) => list.find((l) => l.sourceId === 'src-2');
  for (const band of ['low', 'mid', 'high']) {
    for (const bypass of [false, true]) {
      const result = await h.call('PATCH', '/api/sources/src-2/processing/bandCompressor/' + band, { bypass });
      assert.equal(result.status, 200);
      const cmd = h.langs.at(-1).commands().at(-1);
      assert.ok(cmd.includes('~mxSourceApply.("src-2"'));
      assert.ok(cmd.includes(band + 'Bypass: ' + Number(bypass)));
      assert.doesNotMatch(cmd, /~mx(?:OutputApply|SetLaneSends|ApplyMatrix)|~mxSourceApply\.\("src-1"/);
      const after = await lanes();
      assert.deepEqual(others(after), others(before));
      assert.deepEqual(source(after).destinations, source(before).destinations);
    }
  }
});

test('refus d’une mutation : le rétablissement ne touche que la source concernée', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.sourceWithStages({ name: 'A', firstChannel: 3, width: 2 });
  await h.sourceWithStages({ name: 'B', firstChannel: 1, width: 2 });
  const before = h.langs.at(-1).commands().length;
  h.lang.reject = () => {
    h.lang.reject = null;
    return 'Refus audio';
  };
  const failed = await h.call('PATCH', '/api/sources/src-2/processing/bandCompressor/low', { bypass: false });
  assert.ok(failed.status >= 400);
  const commands = h.langs.at(-1).commands().slice(before).join('\n');
  assert.match(commands, /~mxSourceApply\.\("src-2"/);
  assert.doesNotMatch(commands, /~mxOutputApply|~mxSourceApply\.\("src-1"/);
});

test('anti-DC facultatif : session historique, activation après le gain puis réinitialisation', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  await h.sourceWithStages({ firstChannel: 1, width: 2 });
  const path = '/api/sources/src-1/processing/input';
  const legacy = { gain: 1, mul: 1, add: 0, controlLag: 0 };
  assert.equal((await h.call('PUT', path, legacy)).status, 200);
  assert.equal((await h.call('PATCH', path, { dcBlock: true })).status, 200);
  assert.match(h.langs[0].commands().at(-1), /key: \\inputGain, controls: \(dcBlock: 1\)/);
  assert.equal((await h.call('PUT', path, legacy)).status, 200);
  assert.equal((await h.call('GET', '/api/sources/src-1')).body.processing.input.dcBlock, false);
});

test('API ASIO direct : corriger les paires hors ligne, filtrer les sorties et refuser les canaux absents', async (t) => {
  const windowsAudio = new WindowsAudio(fs.mkdtempSync(path.join(os.tmpdir(), 'mx-ports-')), async (action) =>
    action === 'list' ? { drivers: ['Interface'] } : { inputs: 2, outputs: 6, sampleRate: 48000, bufferFrames: 64 },
  );
  const h = await startHarness({ running: false, engineOptions: { windowsAudio } });
  t.after(() => h.close());
  const ws = new WebSocket('ws://127.0.0.1:' + h.port + '/api/ws');
  const messages = collect(ws);
  await until(() => messages.length > 0);
  const url = '/api/engine/audio';
  assert.deepEqual((await h.call('GET', url)).body.drivers, ['Interface']);
  assert.equal((await h.call('POST', url, { action: 'inspect', driver: 'Interface' })).body.outputs, 6);
  assert.equal((await h.call('PUT', url, { driver: 'Interface', only: null })).status, 200);
  await until(() => messages.some((m) => m.type === 'stateChanged' && m.data.inputDevice.inputChannelCount === 2));
  ws.close();
  assert.equal(messages.filter((m) => m.type === 'stateChanged').at(-1).data.inputDevice.inputChannelCount, 2);
  const cue = '/api/outputs/cue/channels';
  assert.equal((await h.call('PUT', cue, { firstChannel: 7 })).status, 400);
  assert.equal((await h.call('PUT', cue, { firstChannel: 5 })).status, 200);
  const state = (await h.call('GET', '/api/state')).body;
  assert.equal(state.outputChannels.cue, 5);
  assert.equal(state.inputDevice.inputChannelCount, 2);
  const lane = (await h.call('GET', '/api/lanes/lane-cue')).body;
  assert.deepEqual(
    lane.destinationTargets.map((d) => d.firstChannel),
    [1, 3, 5],
  );
  assert.equal((await h.call('POST', '/api/engine/start')).status, 200);
  assert.equal((await h.call('PUT', url, { driver: null, only: null })).status, 409);
});

test('WASAPI partagé : choix de la même interface, validation des sorties et démarrage sans TimoxVasio', async (t) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'mx-wasapi-'));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const endpoint = (id, name, group, channels) => ({ id, name, interface: group, channels, sampleRate: 48000 });
  const inventory = {
    inputs: [endpoint('input', 'Capture USB', 'interface', 8), endpoint('other', 'Autre', 'other', 2)],
    outputs: [endpoint('output', 'Sortie USB', 'interface', 2)],
  };
  const probe = async (action) => {
    assert.equal(action, 'wasapi-list');
    return inventory;
  };
  const windowsAudio = new WindowsAudio(dir, probe);
  const h = await startHarness({
    running: false,
    engineOptions: {
      windowsAudio,
      scDir: dir,
      timoxVasio: {
        prepare() {
          assert.fail('Le démarrage WASAPI ne doit pas préparer TimoxVasio.');
        },
        publishInputs() {
          assert.fail('Le démarrage WASAPI ne doit pas publier de canaux à TimoxVasio.');
        },
      },
    },
  });
  t.after(() => h.close());
  const url = '/api/engine/audio';
  assert.deepEqual((await h.call('POST', url, { action: 'wasapi-list' })).body, inventory);
  const choice = { backend: 'wasapi', input: 'input', output: 'output', mode: 'shared', only: 'master' };
  const other = await h.call('PUT', url, { ...choice, input: 'other' });
  assert.equal(other.status, 400);
  assert.match(other.body.error.message, /même interface/);
  const exclusive = await h.call('PUT', url, { ...choice, mode: 'exclusive' });
  assert.equal(exclusive.status, 400);
  assert.match(exclusive.body.error.message, /scsynth dédié introuvable/);
  assert.equal((await h.call('PUT', url, { ...choice, only: null })).status, 400);
  const result = await h.call('PUT', url, choice);
  assert.equal(result.status, 200);
  assert.equal(result.body.audioBackend, 'wasapi');
  assert.deepEqual(new WindowsAudio(dir, probe).choice, choice);
  assert.equal((await h.call('PUT', '/api/outputs/cue/channels', { firstChannel: 3 })).status, 400);
  assert.deepEqual((await h.call('GET', '/api/lanes/lane-master')).body.destinationTargets, []);
  const started = await h.call('POST', '/api/engine/start');
  assert.equal(started.status, 200, JSON.stringify(started.body));
  assert.equal(started.body.audioClock.sampleRate, 48000);
  assert.equal(started.body.openInputChannels, 8);
  assert.match(h.langs.at(-1).bootScript, /\["Windows WASAPI : Capture USB","Windows WASAPI : Sortie USB"\]/);
  assert.equal((await h.call('POST', '/api/engine/stop')).status, 200);
  inventory.outputs[0].channels = 4;
  assert.equal((await h.call('PUT', url, { ...choice, only: null })).status, 200);
  const target = await h.call('GET', '/api/lanes/lane-cue');
  assert.deepEqual(
    target.body.destinationTargets.map((pair) => pair.firstChannel),
    [1, 3],
  );
  const exclusiveDir = path.join(dir, 'wasapi-exclusive');
  fs.mkdirSync(exclusiveDir);
  fs.writeFileSync(path.join(exclusiveDir, 'scsynth.exe'), '');
  const exclusiveChoice = { ...choice, only: null, mode: 'exclusive' };
  const saved = await h.call('PUT', url, exclusiveChoice);
  assert.equal(saved.status, 200);
  assert.equal(saved.body.audioSelection.mode, 'exclusive');
  assert.equal((await h.call('POST', '/api/engine/start')).status, 200);
  assert.match(h.langs.at(-1).bootScript, /wasapi-exclusive\/scsynth\.exe" !\?/);
});
