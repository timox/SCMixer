import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import { readFileSync, writeFileSync } from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { randomUUID } from 'node:crypto';
import { startHarness } from './helpers/api-harness.js';
import { VstCatalog } from '../src/runtime/vst-catalog.js';

function vstReply(code, direct = true) {
  const save = code.match(/~mxVstSave\.\((.+)\)/);
  if (save) {
    const [, id, file] = JSON.parse('[' + save[1] + ']');
    writeFileSync(file, Buffer.from('native-state-' + id));
    writeFileSync(file + '.params', '0.75\n');
    return 'ok';
  }
  const restored = code.match(/~mxVstOpen\.\(("[^"]*"),("[^"]*"),("[^"]*"),("[^"]*"),(true|false),/);
  if (restored) assert.equal(readFileSync(JSON.parse(restored[4]), 'utf8'), 'native-state-' + JSON.parse(restored[2]));
  const controls = code.match(/~mxVstControls\.\((.+)\)/);
  if (controls) {
    const [, , file, index, value = 0.5] = JSON.parse('[' + controls[1] + ']');
    if (index > 0) return 'index';
    writeFileSync(file, JSON.stringify([true, [[[71], [], value, []]]]));
    return 'ok';
  }
  if (code.includes('~mxVstEditor.')) return 'ok';
  if (code.includes('~mxVstOpen.')) return 'active';
  if (code.includes('~mxVstRemove.') && direct) return 'direct';
  if (code.includes('~mxVstForget.')) return 'forgotten';
}

const vstProbe = async () => [
  {
    Category: 'Audio Module Class',
    'Sub Categories': ['Fx'],
    CID: '0123456789ABCDEF0123456789ABCDEF',
    Name: 'Effet test',
  },
];

test('réanalyse ciblée : un incident réparé rejoint le catalogue, les autres restent intacts', async (t) => {
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'mx-vst-retry-'));
  t.after(() => fs.rm(dir, { recursive: true, force: true }));
  const files = ['A.vst3', 'B.vst3'].map((name) => path.join(dir, name));
  for (const file of files) await fs.writeFile(file, '');
  const calls = [];
  let repaired = false;
  const h = await startHarness({
    running: false,
    engineOptions: {
      vstDirectory: dir,
      vstProbe: async (file) => {
        calls.push(file);
        if (repaired) return vstProbe();
        throw new Error('Échec de test.');
      },
    },
  });
  t.after(() => h.close());
  const catalog = h.engine.vstCatalog;
  const first = await catalog.scan();
  const other = first.issues.find((issue) => issue.file === files[1]);
  assert.equal(other.canRescan, true);
  calls.length = 0;
  repaired = true;
  const route = '/api/plugins/catalog/rescan';
  assert.equal((await h.call('POST', route, { files: [files[0], path.join(dir, 'Inconnu.vst3')] })).status, 400);
  assert.deepEqual(calls, []);
  const started = await h.call('POST', route, { files: [files[0], files[0]] });
  assert.equal(started.status, 202);
  assert.equal(started.body.scanning, true);
  await catalog.pending;
  const updated = (await h.call('GET', '/api/plugins/catalog')).body;
  assert.deepEqual(calls, [files[0]]);
  assert.deepEqual(
    updated.effects.map((effect) => effect.path),
    [files[0]],
  );
  assert.deepEqual(updated.issues, [other]);
  assert.equal(updated.scannedAt, first.scannedAt);
});

test('catalogue hors session audio : scan, préférence confirmée et exclusion immédiate', async (t) => {
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'mx-vst-scan-'));
  t.after(() => fs.rm(dir, { recursive: true, force: true }));
  const file = path.join(dir, 'Effet.vst3');
  await fs.writeFile(file, '');
  const h = await startHarness({ running: false, engineOptions: { vstDirectory: dir, vstProbe } });
  t.after(() => h.close());
  assert.equal((await h.call('POST', '/api/plugins/scan')).status, 202);
  await h.engine.vstCatalog.scan();
  const scanned = await h.call('GET', '/api/plugins/catalog');
  assert.equal(scanned.body.effects[0].name, 'Effet test');
  const settings = { directories: [], blacklist: [file] };
  const denied = await fetch(h.base + '/api/plugins/settings', {
    method: 'PUT',
    headers: { origin: 'https://example.test', 'content-type': 'application/json' },
    body: JSON.stringify(settings),
  });
  assert.equal(denied.status, 400);
  const updated = await h.call('PUT', '/api/plugins/settings', settings);
  assert.equal(updated.status, 200);
  assert.deepEqual(updated.body.effects, []);
  const extra = ['A.vst3', 'B.vst3'].map((name) => path.join(dir, name));
  const excluded = await h.call('POST', '/api/plugins/blacklist', { files: extra });
  assert.equal(excluded.status, 200);
  assert.deepEqual(excluded.body.blacklist, [file, ...extra]);
  assert.equal(
    (await h.call('POST', '/api/plugins/blacklist', { files: [path.join(dir, 'C.vst3'), 'wrong'] })).status,
    400,
  );
  assert.deepEqual((await h.call('GET', '/api/plugins/catalog')).body.blacklist, [file, ...extra]);
  await assert.rejects(h.engine.vstCatalog.resolve(file), { code: 'VALIDATION' });
});

test('chemin VST3 : résolution locale sous le dossier autorisé', async (t) => {
  const temp = await fs.mkdtemp(path.join(os.tmpdir(), 'mx-vst-dir-'));
  t.after(() => fs.rm(temp, { recursive: true, force: true }));
  const root = path.join(temp, 'VST3');
  await fs.mkdir(root);
  const local = path.join(root, 'Effet.vst3'),
    outside = path.join(temp, 'Autre.vst3');
  await fs.writeFile(local, '');
  const catalog = new VstCatalog({ defaultDirectories: [root], probe: vstProbe });
  await fs.writeFile(outside, '');
  assert.equal(await catalog.resolve(local), await fs.realpath(local));
  for (const name of [outside, '../Autre.vst3', 'https://example.test/x.vst3', path.join(root, 'texte.txt')]) {
    await assert.rejects(catalog.resolve(name), { code: 'VALIDATION' });
  }
  await assert.rejects(catalog.resolve(path.join(root, 'Manquant.vst3')), { code: 'NOT_FOUND' });
});

test('extension absente : capacité confirmée et aucun insert fantôme', async (t) => {
  const h = await startHarness({ engineOptions: { vstExtensionResolver: () => null } });
  t.after(() => h.close());
  assert.deepEqual((await h.call('GET', '/api/plugins')).body, { available: false });
  await h.call('POST', '/api/sources', { name: 'Stéréo', firstChannel: 1, width: 2 });
  const reply = await h.call('PUT', '/api/sources/src-1/inserts/' + randomUUID(), {
    pluginPath: 'C:/Effet.vst3',
    beforeStage: 'mix',
  });
  assert.equal(reply.status, 409);
  assert.equal((await h.call('GET', '/api/sources/src-1')).body.inserts, undefined);
});

test('inserts de session : rappel du programme, plugin manquant, isolement, génération et nettoyage', async (t) => {
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'mx-vst-api-'));
  t.after(() => fs.rm(dir, { recursive: true, force: true }));
  const file = path.join(dir, 'Test.vst3');
  await fs.writeFile(file, '');
  const h = await startHarness({
    engineOptions: {
      vstDirectory: dir,
      vstProbe,
      vstExtensionResolver: () => dir,
    },
    lang: { reply: vstReply },
  });
  t.after(() => h.close());
  await h.sourceWithStages({ name: 'Stéréo', firstChannel: 1, width: 2 });
  await h.call('POST', '/api/sources', { name: 'Huit canaux', firstChannel: 3, width: 8 });
  const wide = '/api/sources/src-2/inserts/' + randomUUID();
  const incompatible = '/api/sources/src-2/inserts/' + randomUUID();
  const a = randomUUID(),
    b = randomUUID(),
    root = '/api/sources/src-1/inserts/';
  const body = { pluginPath: file, beforeStage: 'mix' };
  const allLanes = (await h.call('GET', '/api/lanes')).body;
  for (const lane of [allLanes.find((l) => l.outputId === 'master'), allLanes.find((l) => l.sourceId === 'src-1')]) {
    const path = '/api/lanes/' + lane.id;
    const insert = (data) => h.call('POST', path + '/steps', data);
    const split = await insert({
      type: 'splitter',
      after: lane.steps.find((s) => s.stage === (lane.outputId ? 'clipper' : 'eq')).id,
      revision: lane.revision,
    });
    assert.equal(split.status, 200, JSON.stringify(split.body));
    // Le VST3 s'insère dans le couloir de la première bande, à son propre chemin.
    const bandId = split.body.lane.steps.find((s) => s.type === 'splitter').bands[0].laneId;
    const bandPath = '/api/lanes/' + bandId;
    const band = (await h.call('GET', bandPath)).body;
    const added = await h.call('POST', bandPath + '/steps', {
      type: 'vst3',
      pluginPath: file,
      revision: band.revision,
    });
    assert.equal(added.status, 200, JSON.stringify(added.body));
    const step = added.body.lane.steps[0];
    assert.equal(step.plugin.name, 'Effet test');
    assert.ok(step.plugin.state);
    const commands = () =>
      h.langs
        .at(-1)
        .commands()
        .filter((c) => c.includes('~mxVstChannels.')).length;
    const before = commands();
    const same = await h.call('PATCH', bandPath + '/steps/' + step.id, {
      firstChannel: 1,
      revision: added.body.lane.revision,
    });
    assert.equal(same.status, 200);
    assert.equal(commands(), before);
    const bypass = await h.call('PATCH', bandPath + '/steps/' + step.id, {
      bypass: true,
      revision: added.body.lane.revision,
    });
    assert.equal(bypass.status, 200, JSON.stringify(bypass.body));
    const removed = await h.call('DELETE', bandPath + '/steps/' + step.id + '?revision=' + bypass.body.lane.revision);
    assert.equal(removed.status, 200);
    const splitId = split.body.lane.steps.find((s) => s.type === 'splitter').id;
    assert.equal(
      (await h.call('DELETE', path + '/steps/' + splitId + '?revision=' + split.body.lane.revision)).status,
      200,
    );
  }
  assert.equal((await h.call('PUT', wide, body)).status, 201);
  assert.equal((await h.call('DELETE', wide)).status, 204);
  h.lang.reject = (code) =>
    code.includes('~mxVstOpen') ? 'VST3_LAYOUT : largeur demandée 8, entrées [2], sorties [2]' : null;
  assert.equal((await h.call('PUT', incompatible, body)).body.error.code, 'VST3_LAYOUT');
  h.lang.reject = null;
  await h.call('DELETE', incompatible);
  const first = await h.call('PUT', root + a, body);
  assert.equal(first.status, 201, JSON.stringify(first.body));
  assert.equal(first.body.status, 'active');
  assert.equal(first.body.directConfirmed, false);
  const { generation } = first.body;
  const controls = root + a + '/controls';
  const read = await h.call('GET', controls + '?generation=' + generation);
  assert.equal(read.status, 200, JSON.stringify(read.body));
  assert.deepEqual(read.body.parameters[0], { index: 0, name: 'G', unit: '', value: 0.5, display: '' });
  const changed = await h.call('PUT', controls + '/0', { generation, value: 0.75 });
  assert.equal(changed.body.parameters[0].value, 0.75);
  assert.equal((await h.call('PUT', controls + '/0', { generation, value: 1.5 })).status, 400);
  assert.equal((await h.call('PUT', controls + '/1', { generation, value: 0 })).status, 400);
  assert.equal((await h.call('POST', root + a + '/editor', { generation, visible: true })).status, 204);
  assert.equal((await h.call('GET', controls + '?generation=' + (generation + 1))).status, 409);
  assert.equal((await h.call('PUT', root + a, body)).status, 200);
  assert.equal((await h.call('PUT', root + b, body)).status, 201);
  const lane = h.engine.session().lanes.find((l) => l.sourceId === 'src-1');
  const stage = (await h.call('GET', '/api/sources/src-1/processing-graph')).body.find((s) => s.stage === 'eq');
  assert.equal(stage.beforeStep, lane.steps.find((s) => s.stage === 'eq').id);
  const placed = randomUUID();
  const placement = await h.call('PUT', root + placed, { ...body, beforeStep: stage.beforeStep });
  assert.equal(placement.status, 201);
  assert.equal(placement.body.beforeStep, stage.beforeStep);
  assert.equal(placement.body.beforeStage, 'eq');
  const placedLane = h.engine.session().lanes.find((l) => l.id === lane.id);
  assert.equal(placedLane.steps[placedLane.steps.findIndex((s) => s.id === placed) + 1].id, stage.beforeStep);
  const save = h.store.save.bind(h.store);
  h.store.save = () => {
    throw new Error('Disque indisponible');
  };
  try {
    assert.equal((await h.call('DELETE', root + placed)).status, 500);
    assert.equal(h.engine.vstInserts('src-1').find((r) => r.instanceId === placed).status, 'active');
    assert.ok(
      h.engine
        .session()
        .lanes.find((l) => l.id === lane.id)
        .steps.some((s) => s.id === placed),
    );
  } finally {
    h.store.save = save;
  }
  assert.equal((await h.call('DELETE', root + placed)).status, 204);
  const revision = h.engine.session().lanes.find((l) => l.id === lane.id).revision;
  const bypass = await h.call('PATCH', '/api/lanes/' + lane.id + '/steps/' + a, { revision, bypass: true });
  assert.equal(bypass.status, 200, JSON.stringify(bypass.body));
  const preset = await h.call('POST', '/api/presets', { name: 'Temporaire' });
  const saved = h.presets
    .get(preset.body.id)
    .content.lanes.find((l) => l.sourceId === 'src-1')
    .steps.filter((s) => s.type === 'vst3');
  assert.deepEqual(
    saved.map((s) => s.id),
    [a, b],
  );
  assert.equal(Buffer.from(saved[0].plugin.state, 'base64').toString(), 'native-state-' + a);
  assert.deepEqual(saved[0].plugin.parameters, [0.75]);
  assert.equal(saved[0].bypass, true);
  const inserts = async () => (await h.call('GET', '/api/state')).body.sources[0].inserts;
  const reportAge = (age) =>
    h.engine.oscListener.emit('message', {
      address: '/mx/runtime',
      args: [0, 0, 0, 0, 0, 48000, 48000, 64, 512, 0, '', age],
    });
  for (const age of [7, 8, 9]) reportAge(age);
  assert.equal(h.engine.state().status, 'running');
  assert.deepEqual(
    (await inserts()).map((i) => i.status),
    ['unresponsive', 'unresponsive'],
  );
  assert.equal((await h.call('POST', root + a + '/eject', { generation: first.body.generation })).status, 404);
  reportAge(0);
  assert.deepEqual(
    (await inserts()).map((i) => i.status),
    ['active', 'active'],
  );
  // Avis pluginCrashed relayé par sclang : panne publiée, chemin direct confirmé, l'autre instance intacte.
  h.engine.oscListener.emit('message', { address: '/mx/vst-crash', args: [b] });
  h.engine.oscListener.emit('message', { address: '/mx/vst-crash', args: ['inconnu'] });
  assert.deepEqual(
    (await inserts()).map((i) => i.status),
    ['active', 'failed'],
  );
  assert.equal((await h.call('DELETE', root + a)).status, 204);
  assert.equal((await h.call('POST', '/api/presets/' + preset.body.id + '/apply')).status, 200);
  assert.deepEqual(
    (await inserts()).map((i) => i.status),
    ['active', 'active'],
  );
  await h.engine.stop();
  await h.engine.start();
  assert.deepEqual(
    (await inserts()).map((i) => [i.instanceId, i.bypass, i.status]),
    [
      [a, true, 'active'],
      [b, false, 'active'],
    ],
  );
  await fs.unlink(file);
  assert.equal((await h.call('POST', '/api/presets/' + preset.body.id + '/apply')).status, 200);
  assert.deepEqual(
    (await inserts()).map((i) => [i.instanceId, i.status, i.directConfirmed]),
    [
      [a, 'missing', true],
      [b, 'missing', true],
    ],
  );
  await fs.writeFile(file, '');
  assert.equal((await h.call('PUT', root + a, body)).status, 201);
  assert.equal((await h.call('DELETE', root + b)).status, 204);
  assert.ok(h.engine.log().lines.some((line) => line.text.includes('processus isolé du plug-in s’est arrêté')));
});

for (const width of [4, 8, 66]) {
  test('couloir de ' + width + ' canaux : déplacer un VST stéréo sans rouvrir son programme', async (t) => {
    const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'scmixer-pair-'));
    t.after(() => fs.rm(dir, { recursive: true, force: true }));
    const file = path.join(dir, 'Pair.vst3');
    await fs.writeFile(file, '');
    const h = await startHarness({
      engineOptions: { vstDirectory: dir, vstProbe, vstExtensionResolver: () => dir },
      lang: {
        reply: vstReply,
        reject: (code) => {
          if (code.includes('~mxVstOpen.') && code.includes(',nil)')) {
            return `VST3_LAYOUT : largeur demandée ${width}, entrées [2], sorties [2]`;
          }
        },
      },
    });
    t.after(() => h.close());
    await h.sourceWithStages({
      name: 'Paires',
      inputs:
        width !== 4
          ? Array.from({ length: width / 2 }, (_, i) => ({ first: (width === 8 ? 9 : 1) + 2 * i, width: 2 }))
          : [
              { first: 3, width: 2 },
              { first: 1, width: 2 },
            ],
    });
    const lane = (await h.call('GET', '/api/lanes')).body.find((l) => l.sourceId === 'src-1');
    const base = '/api/lanes/' + lane.id;
    const data = { type: 'vst3', pluginPath: file, revision: lane.revision, after: lane.steps[0].id };
    if (width === 8) {
      const split = await h.call('PATCH', base + '/steps/' + lane.steps[0].id, {
        revision: lane.revision,
        pairRouting: { mode: 'separate', gain: 'unity' },
      });
      assert.equal(split.status, 200, JSON.stringify(split.body.error));
      const branch = '/api/lanes/' + split.body.lane.steps[1].bands[2].laneId;
      const band = (await h.call('GET', branch)).body;
      const inserted = await h.call('POST', branch + '/steps', {
        type: 'vst3',
        pluginPath: file,
        revision: band.revision,
      });
      assert.equal(inserted.status, 200, JSON.stringify(inserted.body.error));
      const effect = inserted.body.lane.steps[0];
      assert.equal(effect.routedWidth, 2);
      assert.equal(effect.pluginWidth, 2);
      assert.ok(
        h.langs
          .at(-1)
          .commands()
          .some((c) => c.includes('~mxVstOpen.') && c.includes(',0,2)')),
      );
      return;
    }
    const countOpens = () =>
      h.langs
        .at(-1)
        .commands()
        .filter((command) => command.includes('~mxVstOpen.')).length;
    const before = countOpens();
    const denied = await h.call('POST', base + '/steps', data);
    assert.equal(denied.body.error.code, 'VST3_LAYOUT');
    assert.match(denied.body.error.message, /Choisissez une paire/);
    assert.equal(countOpens(), before + 1);
    assert.equal((await h.call('POST', base + '/steps', { ...data, firstChannel: 2 })).status, 409);
    const added = await h.call('POST', base + '/steps', { ...data, firstChannel: 1 });
    assert.equal(added.status, 200, JSON.stringify(added.body));
    const insert = (lane) => lane.steps.find((s) => s.type === 'vst3');
    const step = insert(added.body.lane);
    assert.equal(step.pluginWidth, 2);
    const route = base + '/steps/' + step.id;
    const patch = (firstChannel, revision = added.body.lane.revision) =>
      h.call('PATCH', route, { firstChannel, revision });
    assert.equal((await patch(width)).status, 400);
    if (width === 66) {
      const high = await patch(65);
      assert.equal(high.status, 200, JSON.stringify(high.body.error));
      assert.equal(insert(high.body.lane).firstChannel, 65);
      return;
    }
    const moved = await patch(3);
    assert.equal(moved.status, 200, JSON.stringify(moved.body));
    assert.equal(insert(moved.body.lane).generation, step.generation);
    assert.equal(insert((await h.call('GET', base)).body).firstChannel, 3);
    assert.deepEqual(moved.body.inverse, { firstChannel: 1 });
    assert.ok(
      h.langs
        .at(-1)
        .commands()
        .some((c) => c.includes(`~mxVstChannels.("src-1","${step.id}",2)`)),
    );
    assert.equal((await patch(1)).status, 409);
    const fold = (revision) =>
      h.call('PATCH', base + '/steps/' + lane.steps[0].id, { revision, pairRouting: { mode: 'sum', gain: 'unity' } });
    const conflict = await fold(moved.body.lane.revision);
    assert.equal(conflict.body.error.code, 'VST3_LAYOUT');
    assert.equal(insert((await h.call('GET', base)).body).firstChannel, 3);
    await h.engine.stop();
    await h.engine.start();
    const restored = (await h.call('GET', base)).body;
    assert.equal(insert(restored).firstChannel, 3);
    assert.equal(insert(restored).pluginWidth, 2);
    assert.equal(insert(restored).status, 'active');
    assert.ok(
      h.langs
        .at(-1)
        .commands()
        .some((c) => c.includes('~mxVstOpen.') && c.includes(',2,2)')),
    );
    const undo = await patch(moved.body.inverse.firstChannel, restored.revision);
    assert.equal(insert(undo.body.lane).firstChannel, 1);
    const folded = await fold(undo.body.lane.revision);
    assert.equal(folded.status, 200, JSON.stringify(folded.body.error));
    assert.equal(insert(folded.body.lane).routedWidth, 2);
    assert.equal((await patch(3, folded.body.lane.revision)).status, 400);
  });
}

test('Wet/Dry entre deux inserts VST3 : le premier précède le prélèvement, le second précède la somme', async (t) => {
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'scmixer-wet-'));
  t.after(() => fs.rm(dir, { recursive: true, force: true }));
  const file = path.join(dir, 'Effect.vst3');
  await fs.writeFile(file, '');
  const h = await startHarness({
    engineOptions: { vstDirectory: dir, vstProbe, vstExtensionResolver: () => dir },
    lang: { reply: vstReply },
  });
  t.after(() => h.close());
  await h.sourceWithStages({ firstChannel: 1, width: 2 });
  let lane = (await h.call('GET', '/api/lanes')).body.find((l) => l.sourceId === 'src-1');
  async function add(after, data) {
    const reply = await h.call('POST', '/api/lanes/' + lane.id + '/steps', { after, revision: lane.revision, ...data });
    assert.equal(reply.status, 200, JSON.stringify(reply.body.error));
    lane = reply.body.lane;
    return lane.steps[lane.steps.findIndex((s) => s.id === after) + 1].id;
  }
  const vst = { type: 'vst3', pluginPath: file };
  const first = await add(lane.steps[0].id, vst);
  const second = await add(first, vst);
  const mix = await add(second, { type: 'selector', mode: 'wetDry', pointB: first });
  await h.engine.restart();
  const commands = h.langs.at(-1).commands();
  for (const [id, anchor] of [
    [first, mix + '#dry'],
    [second, mix],
  ]) {
    const open = commands.find((c) => c.includes('~mxVstOpen.') && c.includes(id));
    assert.ok(open?.includes(JSON.stringify(anchor)), open);
  }
  assert.ok(commands.some((c) => c.includes('~mxLaneInstall') && c.includes(mix + '#dry')));
});
