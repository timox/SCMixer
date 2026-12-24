import test from 'node:test';
import assert from 'node:assert/strict';
import { WebSocket } from 'ws';
import { once } from 'node:events';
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

test('tempo : détail par destinataire, rendu à la déconnexion, état rejoué à la connexion', async (t) => {
  const h = await startHarness({
    lang: {
      reply: (code) => (code.includes('~mxBeatWatch.') || code.includes('~mxBeatStart.') ? 'ok' : undefined),
    },
  });
  t.after(() => h.close());
  const watch = (body) => h.call('PUT', '/api/lanes/beat/watch', body);
  const watches = () =>
    h.langs
      .at(-1)
      .commands()
      .filter((c) => c.includes('~mxBeatWatch.'))
      .map((c) => c.match(/~mxBeatWatch\.\((true|false)\)/)[0]);
  assert.equal((await watch({})).status, 400);
  assert.equal((await watch({ watch: true, client: '../x' })).status, 400);
  // Deux clients : le détail démarre au premier et ne s'arrête qu'au départ du dernier.
  assert.deepEqual((await watch({ watch: true, client: 'a' })).body, { watch: true });
  assert.deepEqual((await watch({ watch: true, client: 'b' })).body, { watch: true });
  assert.deepEqual((await watch({ watch: false, client: 'a' })).body, { watch: false });
  assert.deepEqual(watches(), ['~mxBeatWatch.(true)']);
  // Déconnexion du client b sans demande de retrait : le détail s'arrête avec sa connexion.
  const open = (client) =>
    new Promise((resolve, reject) => {
      const ws = new WebSocket(`ws://127.0.0.1:${h.port}/api/ws?client=${client}`);
      const messages = [];
      ws.on('message', (raw) => messages.push(JSON.parse(raw)));
      ws.once('open', () => resolve({ ws, messages }));
      ws.once('error', reject);
    });
  const b = await open('b');
  b.ws.close();
  for (let i = 0; i < 50 && watches().length < 2; i++) await new Promise((r) => setTimeout(r, 20));
  assert.deepEqual(watches(), ['~mxBeatWatch.(true)', '~mxBeatWatch.(false)']);
  // Horloge active : un nouveau client reçoit son dernier état sans attendre un changement.
  const config = {
    mode: 'metronome',
    point: 'lane-master@entry#1:2',
    bpm: 100,
    cue: { level: -24, accent: 0, meter: 4 },
  };
  assert.equal((await h.call('PUT', '/api/lanes/beat', config)).status, 200);
  const c = await open('c');
  for (let i = 0; i < 50 && !c.messages.some((m) => m.type === 'laneBeat'); i++)
    await new Promise((r) => setTimeout(r, 20));
  assert.deepEqual(c.messages.find((m) => m.type === 'laneBeat')?.data, config);
  c.ws.close();
});

test('tempo : premier état reçu avant l’acquittement du démarrage, puis échec de demande rattrapable', async (t) => {
  let h;
  let failWatch = true;
  const point = 'lane-master@entry#1:2';
  h = await startHarness({
    lang: {
      reply: (code) => {
        if (code.includes('~mxBeatStart.')) {
          // ~mxBeatStart envoie son premier état avant que la commande soit acquittée.
          h.langs.at(-1).listener.emit('message', {
            address: '/mx/beat',
            args: [point, 98, 3, 0, 0, 0, 1, 10, -1, -1, 0, 0, 'na', 'na', 'na', 'na', 0, 1, 0],
          });
          return 'ok';
        }
        return code.includes('~mxBeatWatch.') ? 'ok' : undefined;
      },
      reject: (code) => (failWatch && code.includes('~mxBeatWatch.') ? 'scsynth indisponible' : undefined),
    },
  });
  t.after(() => h.close());
  const frames = [];
  h.engine.on('meter', (e) => e.type === 'laneBeat' && frames.push(e.data));
  const config = { mode: 'follow', point, port: -1, loss: 'pause' };
  assert.equal((await h.call('PUT', '/api/lanes/beat', config)).status, 200);
  assert.equal(frames.at(-1).bpm, 98);
  assert.equal(frames.at(-1).peers, 3);
  assert.equal(h.engine.beatState().bpm, 98);
  // Demande refusée : rien n'est retenu, la suivante est réellement envoyée.
  assert.notEqual((await h.call('PUT', '/api/lanes/beat/watch', { watch: true, client: 'a' })).status, 200);
  failWatch = false;
  assert.deepEqual((await h.call('PUT', '/api/lanes/beat/watch', { watch: true, client: 'a' })).body, { watch: true });
  // Départ de a pendant que scsynth refuse l'arrêt : a ne reste pas inscrit, b relance réellement le détail.
  const ws = new WebSocket(`ws://127.0.0.1:${h.port}/api/ws?client=a`);
  await once(ws, 'open');
  failWatch = true;
  ws.close();
  const sent = () =>
    h.langs
      .at(-1)
      .commands()
      .filter((c) => c.includes('~mxBeatWatch.')).length;
  const before = sent();
  for (let i = 0; i < 100 && sent() === before; i++) await new Promise((r) => setTimeout(r, 20));
  assert.equal(sent(), before + 1);
  failWatch = false;
  assert.deepEqual((await h.call('PUT', '/api/lanes/beat/watch', { watch: true, client: 'b' })).body, { watch: true });
  assert.equal(sent(), before + 2);
});
