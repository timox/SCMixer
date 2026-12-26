import test from 'node:test';
import assert from 'node:assert/strict';
import { probeVst3, parseProbeDescriptor } from '../src/runtime/vst-probe.js';

test('la sonde convertit le GUID Windows en CID Steinberg et conserve les catégories', () => {
  const { plugin } = parseProbeDescriptor(
    '[plugin]\r\nid=01EFCDAB8291EBFA49746D7842736D6B\r\nname=Test\r\nvendor=Test\r\ncategory=Instrument|Synth\r\nsdkversion=VST 3.8.0\r\n[inputs]\r\nname=in',
    'win32',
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
  // Effet stéréo sur une source à 4 canaux : canaux 1-2, 2-3 ou 3-4, pas au-delà.
  assert.equal(vstLayoutFits(layout, 4, 0), false);
  assert.equal(vstLayoutFits(layout, 4), true);
  assert.equal(vstLayoutFits(layout, 4, 3), true);
  assert.equal(vstLayoutFits(layout, 4, 4), false);
  assert.equal(vstLayoutFits(layout, 1), false);
  assert.equal(vstLayoutFits({ inputs: [2], outputs: [1] }, 4), false, 'entrées et sorties différentes');
  assert.equal(parseVstLayout('ERROR: VST3_LAYOUT : largeur demandée 2, entrées [], sorties [2]').inputs.length, 0);
  assert.match(vstLayoutProblem('Telos', layout, 4), /^Telos : entrées 2, sorties 2 canaux ; cette source en a 4\./);
});

test('Linux : le CID natif de SC Probe reste identique au manifeste VST3', () => {
  const cid = '83C38E51FBBE4D46ADEA82843F392FF1';
  const { plugin } = parseProbeDescriptor(
    ['[plugin]', 'name=Timox SC Probe', 'sdkversion=VST 3.8.0', 'id=' + cid, 'category=Fx|Analyzer'].join('\n'),
    'linux',
  );
  assert.equal(plugin.CID, cid);
});
