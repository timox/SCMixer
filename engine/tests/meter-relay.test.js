import test from 'node:test';
import assert from 'node:assert/strict';
import { MeterRelay, toDb } from '../src/runtime/meter-relay.js';

const relay = () => new MeterRelay((id) => (id === 3 ? 'src-1' : null));

test('crêtes et RMS mesurés par entrée identifiée dans l’ordre réel de la chaîne', () => {
  const r = new MeterRelay(
    () => 'src-1',
    () => [
      { id: 'src-1.in3', width: 2 },
      { id: 'src-1.in1', width: 1 },
    ],
  );
  const ev = r.handle({ address: '/mx/source-meter', args: [1001, 3, 0.1, 0.01, 1, 0.1, 0.01, 0.001] });
  assert.deepEqual(ev.data.inputs, [
    { inputId: 'src-1.in3', peakDb: 0, rmsDb: -20 },
    { inputId: 'src-1.in1', peakDb: -40, rmsDb: -60 },
  ]);
});

test('sourceMeter : maximum des crêtes et des RMS sur 5 canaux', () => {
  const ev = relay().handle({
    address: '/mx/source-meter',
    args: [1001, 3, 0.1, 0.01, 0.5, 0.05, 0.2, 0.3, 0.25, 0.02, 0.4, 0.1],
  });
  assert.equal(ev.type, 'sourceMeter');
  assert.equal(ev.data.channels.length, 5);
  assert.deepEqual(ev.data.channels[0], { peakDb: -20, rmsDb: -40 });
  assert.ok(ev.data.channels[1].peakDb > ev.data.channels[0].peakDb);
  assert.equal(ev.data.sourceId, 'src-1');
  assert.ok(Math.abs(ev.data.peakDb - 20 * Math.log10(0.5)) < 1e-9);
  assert.ok(Math.abs(ev.data.rmsDb - 20 * Math.log10(0.3)) < 1e-9);
});

test('mesures de bande et de destination identifiées, valeurs absentes ignorées', () => {
  const reduction = relay().handle({ address: '/mx/gain-reduction', args: ['src-1', 'bandCompressor', 2, 0.5] });
  assert.ok(Math.abs(reduction.data.reductionDb - 6.0206) < 0.0001);
  assert.equal(reduction.data.band, 2);
  const read = (args) => relay().handle({ address: '/mx/lane-meter', args });
  assert.deepEqual(read(['band-L', -1, 0, 0, 1, 1]), {
    type: 'laneMeter',
    data: {
      target: 'band-L',
      channel: -1,
      peakDb: 0,
      rmsDb: 0,
      channels: [
        { peakDb: -120, rmsDb: -120 },
        { peakDb: 0, rmsDb: 0 },
      ],
    },
  });
  assert.deepEqual(read(['master/destination/0', 1, 0, 0]).data, {
    target: 'master/destination/0',
    channel: 1,
    peakDb: -120,
    rmsDb: -120,
  });
  for (const bad of [
    [34, 0, 0, 0],
    ['band-L', -1, 0],
    ['band-L', -1, NaN, 0],
  ])
    assert.equal(read(bad), null);
});

test('niveau 0, NaN ou -Infinity : plancher -120 dB', () => {
  const ev = relay().handle({ address: '/mx/source-meter', args: [1, 3, 0, 0] });
  assert.deepEqual(ev.data, {
    sourceId: 'src-1',
    peakDb: -120,
    rmsDb: -120,
    channels: [{ peakDb: -120, rmsDb: -120 }],
  });
  const nan = relay().handle({ address: '/mx/source-meter', args: [1, 3, NaN, Infinity * 0] });
  assert.equal(nan.data.peakDb, -120);
  assert.equal(nan.data.rmsDb, -120);
});

test('meterId inconnu ou adresse inconnue : null sans exception', () => {
  assert.equal(relay().handle({ address: '/mx/source-meter', args: [1, 99, 0.5, 0.5] }), null);
  assert.equal(relay().handle({ address: '/mx/source-meter', args: [1, 3] }), null);
  assert.equal(relay().handle({ address: '/mx/ack', args: [1, 'ok', ''] }), null);
  assert.equal(relay().handle({ address: '/autre', args: [] }), null);
  assert.equal(relay().handle({ address: '/mx/output-meter', args: [1, 7, 0.5, 0.5] }), null);
  const throwing = new MeterRelay(() => {
    throw new Error('x');
  });
  assert.equal(throwing.handle({ address: '/mx/source-meter', args: [1, 3, 0.5, 0.5] }), null);
});

test('outputMeter : ID 0..3 vers master/cue et left/right', () => {
  const r = relay();
  const expected = [
    ['master', 'left'],
    ['master', 'right'],
    ['cue', 'left'],
    ['cue', 'right'],
  ];
  expected.forEach(([output, channel], id) => {
    const ev = r.handle({ address: '/mx/output-meter', args: [1000, id, 1, 0.5] });
    assert.equal(ev.type, 'outputMeter');
    assert.equal(ev.data.output, output);
    assert.equal(ev.data.channel, channel);
    assert.ok(Math.abs(ev.data.peakDb) < 1e-9);
    assert.ok(Math.abs(ev.data.rmsDb - 20 * Math.log10(0.5)) < 1e-9);
  });
});

test('masterSpectrum : 31 bandes par canal converties en dBFS, message incomplet ignoré', () => {
  const values = [0.5, 0.25, 0.125, 0.0625];
  const args = [7002, 0, ...values.flatMap((v) => Array(31).fill(v))];
  const ev = relay().handle({ address: '/mx/spectrum', args });
  assert.equal(ev.type, 'masterSpectrum');
  assert.deepEqual(Object.keys(ev.data), ['left', 'right', 'mid', 'side']);
  assert.equal(ev.data.left.length, 31);
  assert.ok(Math.abs(ev.data.left[0] - 20 * Math.log10(0.5)) < 1e-9);
  assert.ok(Math.abs(ev.data.right[0] - 20 * Math.log10(0.25)) < 1e-9);
  assert.equal(relay().handle({ address: '/mx/spectrum', args: args.slice(0, -1) }), null);
});

test('engineRuntimeChanged : champs mappés, lastFail vide devient null, âge de la dernière réponse de scsynth en ms', () => {
  const args = [12.5, 20, 7, 300, 4, 48000, 47999.5, 64, 256, 11.2, '', 0.2504];
  const ev = relay().handle({ address: '/mx/runtime', args });
  assert.deepEqual(ev, {
    type: 'engineRuntimeChanged',
    data: {
      cpuAvg: 12.5,
      cpuPeak: 20,
      synths: 7,
      ugens: 300,
      groups: 4,
      sampleRateRequested: 48000,
      sampleRateActual: 47999.5,
      blockSize: 64,
      hardwareBufferFrames: 256,
      latencyMs: 11.2,
      lastFail: null,
      scsynthReplyAgeMs: 250,
    },
  });
  const fail = relay().handle({ address: '/mx/runtime', args: [...args.slice(0, 10), '/s_new : erreur', 0] });
  assert.equal(fail.data.lastFail, '/s_new : erreur');
  // Ancien format sans âge de réponse : refusé.
  assert.equal(relay().handle({ address: '/mx/runtime', args: args.slice(0, 11) }), null);
  assert.equal(relay().handle({ address: '/mx/runtime', args: [1, 2] }), null);
});

test('écrêtage effectif sur chaque sortie, y compris un seul canal', () => {
  const pulse = (id, left, right) => relay().handle({ address: '/mx/output-clip', args: [100, id, left, 0, right, 0] });
  assert.deepEqual(pulse(0, 0.1, 0), { type: 'outputClip', data: { output: 'master' } });
  assert.deepEqual(pulse(1, 0, 0.1), { type: 'outputClip', data: { output: 'cue' } });
  assert.equal(pulse(0, 0, 0), null);
  assert.equal(pulse(2, 1, 1), null);
  assert.equal(pulse(0, NaN, 0), null);
});

test('laneSpectrum : 31 bandes en dBFS pour le couloir désigné par sclang', () => {
  const values = Array.from({ length: 31 }, (_, i) => (i === 0 ? 0.1 : 0));
  const ev = relay().handle({ address: '/mx/lane-spectrum', args: ['lane-1', ...values] });
  assert.equal(ev.type, 'laneSpectrum');
  assert.equal(ev.data.laneId, 'lane-1');
  assert.equal(ev.data.bands.length, 31);
  assert.equal(ev.data.bands[0], -20);
  assert.equal(ev.data.bands[1], -120);
});

test('laneSpectrum : couloir absent, nombre de bandes faux ou valeur non finie ignorés', () => {
  const values = Array(31).fill(0.5);
  assert.equal(relay().handle({ address: '/mx/lane-spectrum', args: [1001, ...values] }), null);
  assert.equal(relay().handle({ address: '/mx/lane-spectrum', args: ['', ...values] }), null);
  // Après un insert VST3 : une réponse de placement complète, avec ou sans échec.
  for (const reply of ['ok|lane-1@vst', 'ok|', 'failed|Analyse non chargée'])
    assert.deepEqual(relay().handle({ address: '/mx/lane-spectrum-placement', args: [reply] }), {
      type: 'laneSpectrumPlacement',
      data: { reply },
    });
  assert.equal(relay().handle({ address: '/mx/lane-spectrum-placement', args: [] }), null);
  assert.equal(relay().handle({ address: '/mx/lane-spectrum-placement', args: [3] }), null);
  assert.equal(relay().handle({ address: '/mx/lane-spectrum-placement', args: ['lane-1@vst'] }), null);
  assert.equal(relay().handle({ address: '/mx/lane-spectrum', args: ['lane-1', ...values.slice(1)] }), null);
  assert.equal(relay().handle({ address: '/mx/lane-spectrum', args: ['lane-1', NaN, ...values.slice(1)] }), null);
});

test('laneSpectrum : crête et LUFS momentanés indépendants du mid, silence et multicanal', () => {
  const frame = (peak, power) =>
    relay().handle({ address: '/mx/lane-spectrum', args: ['lane-1@eq', ...Array(31).fill(0), peak, power] })?.data;
  const stereo = frame(0.5, 0.01);
  assert.equal(stereo.bands.length, 31);
  assert.equal(stereo.peakDb, toDb(0.5));
  assert.equal(stereo.momentaryLufs, -20.691);
  assert.equal(frame(0, 0).momentaryLufs, null);
  assert.equal(frame(1, -1).momentaryLufs, undefined);
  assert.equal(frame(1, NaN), undefined);
});

test('sonde : niveaux stéréo, défaut mémorisé par point et retrait', () => {
  const r = relay();
  const frame = (point, bad = 0) =>
    r.handle({ address: '/mx/lane-spectrum', args: [point, ...Array(31).fill(0), 0.5, 0.01, bad, 0.25, 0.4, -1, 0.6] })
      .data;
  for (let i = 0; i < 5; i++) frame('a', i === 0 ? 2 : 0);
  const data = frame('a');
  assert.equal(data.rmsDb, toDb(0.25));
  assert.equal(data.crestDb, toDb(0.5) - toDb(0.25));
  assert.equal(data.truePeakDbtp, toDb(0.6));
  assert.equal(data.correlation, -1);
  assert.equal(data.dcOffset, 0.4);
  assert.equal(data.invalidSignal, true);
  assert.equal(frame('b').invalidSignal, false);
  r.retainPoints(new Set(['b']));
  assert.equal(frame('a').invalidSignal, false);
});

test('sonie : seuils, amorçage, reconstruction, LRA et remise à zéro', () => {
  const r = relay();
  const frame = () => r.handle({ address: '/mx/lane-spectrum', args: ['a', ...Array(38).fill(0)] }).data;
  const sample = (node, i, power) => r.handle({ address: '/mx/lane-loudness', args: ['a', node, i, power, power] });
  for (let i = 1; i <= 4; i++) sample(1, i, 1);
  assert.equal(frame().integratedLufs, null);
  sample(1, 5, 0.01);
  sample(1, 6, 0.000001);
  sample(1, 7, 0);
  assert.equal(frame().integratedLufs, -20.691);
  assert.equal(frame().shortLufs, null);
  sample(1, 31, 0.01);
  sample(1, 41, 0.1);
  assert.equal(frame().loudnessRangeLu, 10);
  assert.equal(frame().shortLufs, -10.691);
  const integrated = frame().integratedLufs;
  const multi = r.handle({ address: '/mx/lane-spectrum', args: ['a', ...Array(32).fill(0), -1, 0, 0, 0, 2, -1] }).data;
  for (const key of ['momentaryLufs', 'shortLufs', 'integratedLufs', 'loudnessRangeLu'])
    assert.equal(key in multi, false);
  assert.equal(frame().shortLufs, null);
  sample(2, 1, 1);
  assert.equal(frame().integratedLufs, integrated);
  assert.equal(frame().shortLufs, null);
  r.retainPoints(new Set());
  assert.equal(frame().integratedLufs, undefined);
});

test('sonde multicanal : niveaux individuels et clé de la paire', () => {
  const meter = relay();
  const frame = (point, levels) =>
    meter.handle({ address: '/mx/lane-spectrum', args: [point, ...Array(38).fill(0), ...levels] }).data;
  assert.deepEqual(frame('music@eq', [0, 0.1, 1, 0.01]).channelRmsDb.map(Math.round), [-120, -20, 0, -40]);
  const pair = frame('music@eq#3:2', [1, 0.01]);
  assert.equal(pair.after, 'eq');
  assert.equal(pair.point, 'music@eq#3:2');
  assert.deepEqual(pair.channels, { first: 3, width: 2 });
});
