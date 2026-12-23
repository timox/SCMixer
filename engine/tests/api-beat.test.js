import test from 'node:test';
import assert from 'node:assert/strict';
import { startHarness } from './helpers/api-harness.js';

test('tempo : validation des canaux, horloge unique, relais et arrêt explicite ou PANIC', async (t) => {
  const h = await startHarness({
    lang: {
      reply: (code) =>
        code.includes('~mxBeatPorts.')
          ? 'A\nB'
          : code.includes('~mxBeatCue.') || code.includes('~mxBeatStart.') || code.includes('~mxBeatConfirm.')
            ? 'ok'
            : undefined,
    },
  });
  t.after(() => h.close());
  const api = '/api/lanes/beat',
    set = (body) => h.call('PUT', api, body);
  assert.deepEqual((await h.call('GET', api)).body.ports, ['A', 'B']);
  const config = {
    mode: 'publish',
    port: 1,
    midiMs: -23,
    linkMs: 17,
    cue: { level: -24, accent: 6, meter: 3 },
    loss: 'pause',
    point: 'lane-master@entry#1:2',
  };
  for (const invalid of [
    { mode: 'bad' },
    { loss: undefined },
    { point: 'lane-master@entry#2:2' },
    { point: 'lane-master@entry' },
    { port: 0.5 },
    { lowHz: 19 },
    { midiMs: -1001 },
    { mode: 'follow' },
    { cue: { level: -2, accent: 6, meter: 4 } },
    { cue: { level: -24, accent: 0, meter: 0 } },
  ])
    assert.equal((await set({ ...config, ...invalid })).status, 400);
  const manual = { mode: 'metronome', point: config.point, bpm: 99.5, cue: config.cue };
  assert.equal((await set({ ...manual, port: 1 })).status, 400);
  assert.equal((await set(manual)).status, 200);
  assert.ok(h.langs.at(-1).commands().at(-1).includes('\\audio,-1,false,false,0,0,true,-24,3,6,0,99.5'));
  assert.equal((await set({ mode: 'off' })).status, 200);
  const started = await set(config);
  assert.equal(started.status, 200, JSON.stringify(started.body));
  const lang = h.langs.at(-1);
  assert.ok(lang.commands().at(-1).includes('\\publish,1,false,false,-23,17,true,-24,3,6'));
  assert.equal((await set(config)).status, 409);
  const frames = [];
  h.engine.on('meter', (e) => {
    if (e.type === 'laneBeat') frames.push(e.data);
  });
  const send = () =>
    lang.listener.emit('message', {
      address: '/mx/beat',
      args: [config.point, 120, 2, 1, 1, 0, 1, 123, 100, 100, 1, 119, -5, 2, 0.3],
    });
  send();
  assert.equal(frames[0].bpm, 120);
  assert.equal(frames[0].phaseMs, -5);
  assert.equal(frames[0].driftMsMin, 2);
  assert.equal(frames[0].midiLateMs, 0.3);
  assert.equal((await set({ mode: 'click', cue: null })).status, 200);
  send();
  assert.equal(frames.at(-1).cue, undefined);
  assert.equal((await set({ mode: 'click', cue: config.cue })).status, 200);
  send();
  assert.deepEqual(frames.at(-1).cue, config.cue);
  const grid = { mode: 'grid', a: 120, b: 2120, count: 4 };
  assert.equal((await set({ ...grid, b: 120 })).status, 400);
  assert.equal((await set(grid)).status, 200);
  assert.ok(lang.commands().at(-1).includes('~mxBeatConfirm.(120,2120,4,0,0,false)'));
  assert.equal((await set({ ...grid, bpm: 601 })).status, 400);
  assert.equal((await set({ ...grid, offset: -130 })).status, 400);
  assert.equal((await set({ ...grid, bpm: 95.5, offset: 8 })).status, 200);
  assert.ok(lang.commands().at(-1).includes('120,2120,4,95.5,8,false'));
  assert.equal(frames[0].peers, 2);
  assert.equal((await set({ mode: 'off' })).status, 200);
  send();
  assert.deepEqual(frames.at(-1), { mode: 'off' });
  assert.equal((await set({ ...config, linkMs: 0, mode: 'follow' })).status, 200);
  assert.equal((await set(grid)).status, 409);
  assert.equal((await h.call('POST', '/api/processing/panic', { enabled: true })).status, 200);
  assert.deepEqual(frames.at(-1), { mode: 'off' });
  assert.equal((await set(config)).status, 409);
});

test('tempo sans MIDI : journal par transition et absence de trame distincte du silence', async (t) => {
  const h = await startHarness({ lang: { reply: (code) => (code.includes('~mxBeatStart.') ? 'ok' : undefined) } });
  t.after(() => h.close());
  const point = 'lane-master@entry#1:2';
  const set = (body) => h.call('PUT', '/api/lanes/beat', body);
  const logs = () =>
    h.engine
      .log()
      .lines.filter((l) => l.text.startsWith('Tempo ·'))
      .map((l) => l.text)
      .join('\n');
  const lang = h.langs.at(-1);
  const start = { mode: 'audio', port: -1, point, loss: 'pause' };
  const events = [];
  h.engine.on('meter', (event) => {
    if (event.type === 'laneBeat') events.push(event.data);
  });
  assert.equal((await set(start)).status, 200);
  assert.deepEqual(events, [start]);
  assert.ok(lang.commands().at(-1).includes('\\audio,-1'));
  assert.ok(!lang.commands().some((c) => c.includes('~mxBeatPorts.')));
  assert.match(logs(), /sans MIDI/);
  await new Promise((resolve) => setTimeout(resolve, 2100));
  assert.match(logs(), /Aucune mesure reçue/);
  const frame = (peak, bpm = 0, lost = 0) =>
    lang.listener.emit('message', {
      address: '/mx/beat',
      args: [
        point,
        bpm,
        0,
        0,
        0,
        lost,
        0,
        3000,
        -1,
        -1,
        0,
        bpm,
        'na',
        'na',
        'na',
        'na',
        90,
        bpm ? 1 : 0,
        1,
        2900,
        3000,
        peak,
      ],
    });
  lang.listener.emit('message', {
    address: '/mx/beat',
    args: [point, 0, 0, 0, 0, 0, 0, 2100, -1, -1, 0, 0, 'na', 'na', 'na', 'na', 0, 0, 0, 2100, 0],
  });
  assert.match(logs(), /Silence/);
  frame(0.5);
  assert.match(logs(), /Signal reçu · crête -6.0 dBFS/);
  assert.match(logs(), /Première attaque/);
  frame(0.5, 128);
  assert.match(logs(), /Tempo verrouillé · 128.00 BPM/);
  const stable = logs();
  for (let i = 0; i < 100; i++) frame(0.5, 128);
  assert.equal(logs(), stable);
  frame(0, 128, 1);
  assert.match(logs(), /Signal perdu/);
  assert.equal((await set({ mode: 'off' })).status, 200);
  assert.match(logs(), /arrêt/);
});

test('tempo : détail envoyé seulement tant qu’un destinataire le demande', async (t) => {
  const h = await startHarness({
    lang: { reply: (code) => (code.includes('~mxBeatWatch.') ? 'ok' : undefined) },
  });
  t.after(() => h.close());
  const watch = (body) => h.call('PUT', '/api/lanes/beat/watch', body);
  assert.equal((await watch({})).status, 400);
  assert.equal((await watch({ watch: 'oui' })).status, 400);
  const on = await watch({ watch: true });
  assert.equal(on.status, 200, JSON.stringify(on.body));
  assert.deepEqual(on.body, { watch: true });
  assert.ok(h.langs.at(-1).commands().at(-1).includes('~mxBeatWatch.(true)'));
  assert.deepEqual((await watch({ watch: false })).body, { watch: false });
  assert.ok(h.langs.at(-1).commands().at(-1).includes('~mxBeatWatch.(false)'));
});
