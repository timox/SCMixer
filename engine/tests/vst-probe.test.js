import test from 'node:test';
import assert from 'node:assert/strict';
import { probeVst3, parseProbeDescriptor } from '../src/runtime/vst-probe.js';

test('la sonde convertit le GUID Windows en CID Steinberg et conserve les catégories', () => {
  const { plugin } = parseProbeDescriptor(
    '[plugin]\r\nid=01EFCDAB8291EBFA49746D7842736D6B\r\nname=Test\r\nvendor=Test\r\ncategory=Instrument|Synth\r\nsdkversion=VST 3.8.0\r\n[inputs]\r\nname=in',
  );
  assert.deepEqual(plugin, {
    CID: 'ABCDEF019182FAEB49746D7842736D6B',
    Name: 'Test',
    Vendor: 'Test',
    Category: 'Audio Module Class',
    'Sub Categories': ['Instrument', 'Synth'],
  });
});

test('les indices de classes de la fabrique sont hexadécimaux et peuvent être discontinus', () => {
  assert.deepEqual(parseProbeDescriptor('[subplugins]\nn=2\nComp,0\nSynth,a\n'), { indexes: [0, 10] });
  assert.throws(() => parseProbeDescriptor('[subplugins]\nn=2\nComp,0\n'), /Index|incomplète/);
  assert.throws(() => parseProbeDescriptor('[plugin]\nname=truncated'), /identifiable/);
});

test('une sonde annulée ne lance aucun processus', async () => {
  await assert.rejects(probeVst3('unavailable.vst3', { signal: AbortSignal.abort() }), { name: 'AbortError' });
});

test(
  'Windows : la sonde auxiliaire rapporte les classes du VST3 installé',
  {
    skip: !(process.platform === 'win32' && process.env.SCMIXER_VST_EXTENSION && process.env.SCMIXER_HOST_TEST_EFFECT),
  },
  async () => {
    const classes = await probeVst3(process.env.SCMIXER_HOST_TEST_EFFECT);
    assert.ok(classes.some((c) => c['Sub Categories'].includes('Fx') && /^[0-9A-F]{32}$/.test(c.CID)));
  },
);

test('VST3_LAYOUT : disposition lue dans le refus de SuperCollider, message de largeur', async () => {
  const { parseVstLayout, vstLayoutFits, vstLayoutProblem } = await import('../src/runtime/vst-inserts.js');
  const layout = parseVstLayout('ERROR: VST3_LAYOUT : largeur demandée 4, entrées [2], sorties [2]');
  assert.deepEqual(layout, { width: 4, inputs: [2], outputs: [2] });
  assert.equal(vstLayoutFits(layout, 4), false);
  assert.equal(vstLayoutFits(layout, 2), true);
  assert.equal(parseVstLayout('ERROR: VST3_LAYOUT : largeur demandée 2, entrées [], sorties [2]').inputs.length, 0);
  assert.match(vstLayoutProblem('Telos', layout, 4), /^Telos : entrées 2, sorties 2 canaux ; cette source en a 4\./);
});
