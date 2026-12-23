import { deflateSync } from 'node:zlib';
import assert from 'node:assert/strict';
import test from 'node:test';
import { startHarness } from './helpers/api-harness.js';

const prop = (k, v) => `<property><key>${k}</key><value>${v}</value></property>`;
const frame = (x, y, w, h) => prop('frame', `<x>${x}</x><y>${y}</y><w>${w}</w><h>${h}</h>`);
const control = (type, name, geometry, nested = '', extra = '') =>
  `<node type="${type}"><properties>${prop('name', name)}${geometry}${extra}</properties><children>${nested}</children></node>`;
const file = (nested, prefix = '') =>
  deflateSync(
    `${prefix}<lexml version="5">${control('GROUP', 'root', frame(0, 0, 800, 600), nested)}</lexml>`,
  ).toString('base64');

test('TouchOSC : import révisé en pixels, liaison aux commandes puis sauvegarde et export', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const { body: model } = await h.call('POST', '/api/presets', { name: 'Mixxx', template: 'fourStereo' });
  const api = '/api/models/' + model.id;
  const { body: initial } = await h.call('GET', api);
  const versions = { revision: initial.revision, layoutRevision: initial.maquette.layoutRevision };
  const group = control(
    'GROUP',
    'deck',
    frame(120, 80, 200, 300),
    control('FADER', 's0.level', frame(6, 12, 41, 118)) +
      control('BOX', 's0.probe', frame(6, 145, 180, 122)) +
      control('FADER', 's0.air', frame(64, 12, 100, 40), '', prop('orientation', '3')),
  );
  const importFile = (file) => h.call('POST', api + '/layout/touchosc', { ...versions, file });
  const result = await importFile(file(group));
  assert.equal(result.status, 200, JSON.stringify(result.body));
  assert.deepEqual(result.body.touchosc.items, {
    's0.level': { shape: 'vertical', frame: [126, 92, 41, 118] },
    's0.probe': { shape: '', frame: [126, 225, 180, 122] },
    's0.air': { shape: 'horizontal', inverted: true, frame: [184, 92, 100, 40] },
  });
  assert.deepEqual((await h.call('GET', api)).body.maquette, initial.maquette);
  for (const invalid of [
    file(group + group),
    file(control('RADIAL', 's0.mute', frame(0, 1, 50, 50))),
    file(control('FADER', 's0.fake', frame(0, 1, 50, 50))),
    file(control('FADER', 's0.level', frame(795, 0, 50, 50))),
    file(control('BOX', 's0.probe', frame(0, 0, 180, 40))),
    file(control('FADER', 's0.level', frame(0, 0, 50, 50), '', prop('orientation', '5'))),
    file(control('BUTTON', 's0.cue', frame(10, 1, 50, 50), '', prop('script', 'send()'))),
    file(group, '<!DOCTYPE lexml [<!ENTITY x SYSTEM "file:///tmp/test">]>'),
    Buffer.from('not a tosc').toString('base64'),
  ]) {
    const refused = await importFile(invalid);
    assert.equal(refused.status, 400, JSON.stringify(refused.body));
  }
  const layout = { console: true, touchosc: result.body.touchosc };
  const saved = await h.call('PUT', api + '/layout', { ...versions, layout, icon: '' });
  assert.equal(saved.status, 200, JSON.stringify(saved.body));
  assert.equal((await importFile(file(group))).status, 409);
  const exported = await h.call('POST', api + '/export', { ...versions, layoutRevision: saved.body.layoutRevision });
  assert.equal(exported.status, 200, JSON.stringify(exported.body));
  assert.deepEqual(exported.body.layout, layout);
  assert.deepEqual(exported.body.program, initial.profile.program);
});

test('TouchOSC : une maquette décompressée de plus de 100 Kio reste enregistrable', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const { body: model } = await h.call('POST', '/api/presets', { name: 'Mixxx', template: 'fourStereo' });
  const api = '/api/models/' + model.id;
  const { body: initial } = await h.call('GET', api);
  const versions = { revision: initial.revision, layoutRevision: initial.maquette.layoutRevision };
  const labels = Array.from({ length: 512 }, (_, index) =>
    control('LABEL', 'label-' + index, frame(1, 150 + Math.floor(index / 16) * 12, 210, 12)).replace(
      '</node>',
      `<values><value><key>text</key><default>${'A'.repeat(160)}</default></value></values></node>`,
    ),
  ).join('');
  const input = file(control('FADER', 's0.level', frame(6, 12, 41, 118)) + labels);
  const imported = await h.call('POST', api + '/layout/touchosc', { ...versions, file: input });
  assert.equal(imported.status, 200, JSON.stringify(imported.body.error));
  const draft = { ...versions, layout: { touchosc: imported.body.touchosc }, icon: '' };
  assert.ok(Buffer.byteLength(JSON.stringify(draft)) > 100 * 1024);
  const saved = await h.call('PUT', api + '/layout', draft);
  assert.equal(saved.status, 200, JSON.stringify(saved.body.error));
  assert.equal(saved.body.layout.touchosc.decorations.length, 512);
});
