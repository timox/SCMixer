import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import { writeFileSync } from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { EventEmitter, once } from 'node:events';
import { randomUUID } from 'node:crypto';
import { startHarness } from './helpers/api-harness.js';
import { VstCatalog } from '../src/runtime/vst-catalog.js';

function vstReply(code, direct = true) {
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

const vstProbe = async () => [{Category:'Audio Module Class', 'Sub Categories':['Fx'], CID:'0123456789ABCDEF0123456789ABCDEF', Name:'Effet test'}];

test('catalogue hors session audio : scan, préférence confirmée et exclusion immédiate', async t => {
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'mx-vst-scan-'));
  t.after(() => fs.rm(dir, {recursive:true, force:true}));
  const file = path.join(dir, 'Effet.vst3');
  await fs.writeFile(file, '');
  const h = await startHarness({running:false, engineOptions:{vstDirectory:dir, vstProbe}});
  t.after(() => h.close());
  assert.equal((await h.call('POST', '/api/plugins/scan')).status, 202);
  await h.engine.vstCatalog.scan();
  const scanned = await h.call('GET', '/api/plugins/catalog');
  assert.equal(scanned.body.effects[0].name, 'Effet test');
  const settings = {directories:[], blacklist:[file]};
  const denied = await fetch(h.base + '/api/plugins/settings', {method:'PUT',
    headers:{origin:'https://example.test', 'content-type':'application/json'}, body:JSON.stringify(settings)});
  assert.equal(denied.status, 400);
  const updated = await h.call('PUT', '/api/plugins/settings', settings);
  assert.equal(updated.status, 200);
  assert.deepEqual(updated.body.effects, []);
  const extra = ['A.vst3', 'B.vst3'].map(name => path.join(dir,name));
  const excluded = await h.call('POST','/api/plugins/blacklist',{files:extra});
  assert.equal(excluded.status,200);
  assert.deepEqual(excluded.body.blacklist,[file,...extra]);
  assert.equal((await h.call('POST','/api/plugins/blacklist',{files:[path.join(dir,'C.vst3'),'wrong']})).status,400);
  assert.deepEqual((await h.call('GET','/api/plugins/catalog')).body.blacklist,[file,...extra]);
  await assert.rejects(h.engine.vstCatalog.resolve(file), {code:'VALIDATION'});
});

test('chemin VST3 : résolution locale sous le dossier autorisé', async (t) => {
  const temp = await fs.mkdtemp(path.join(os.tmpdir(), 'mx-vst-dir-'));
  t.after(() => fs.rm(temp, { recursive: true, force: true }));
  const root = path.join(temp, 'VST3');
  await fs.mkdir(root);
  const local = path.join(root, 'Effet.vst3'), outside = path.join(temp, 'Autre.vst3');
  await fs.writeFile(local, '');
  const catalog = new VstCatalog({defaultDirectories:[root], probe:vstProbe});
  await fs.writeFile(outside, '');
  assert.equal(await catalog.resolve(local), await fs.realpath(local));
  for (const name of [outside, '../Autre.vst3', 'https://example.test/x.vst3', path.join(root, 'texte.txt')]) {
    await assert.rejects(catalog.resolve(name), { code: 'VALIDATION' });
  }
  await assert.rejects(catalog.resolve(path.join(root, 'Manquant.vst3')), { code: 'NOT_FOUND' });
});

test('extension absente : capacité confirmée et aucun insert fantôme', async t => {
  const h = await startHarness({ engineOptions: { vstExtensionResolver: () => null } });
  t.after(() => h.close());
  assert.deepEqual((await h.call('GET', '/api/plugins')).body, { available: false });
  await h.call('POST', '/api/sources', { name: 'Stéréo', firstChannel: 1, width: 2 });
  const reply = await h.call('PUT', '/api/sources/src-1/inserts/' + randomUUID(), { pluginPath: 'C:/Effet.vst3', beforeStage: 'mix' });
  assert.equal(reply.status, 409);
  assert.equal((await h.call('GET', '/api/sources/src-1')).body.inserts, undefined);
});

test('inserts temporaires : états confirmés, isolement, génération et nettoyage', async t => {
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'mx-vst-api-'));
  t.after(() => fs.rm(dir, { recursive: true, force: true }));
  const file = path.join(dir, 'Test.vst3');
  await fs.writeFile(file, '');
  const supervisor = new EventEmitter();
  const ejected = [];
  supervisor.open = async ({ open }) => open();
  supervisor.eject = async key => ejected.push(key);
  supervisor.close = async () => {};
  supervisor.dispose = async () => {};
  const h = await startHarness({
    engineOptions: { vstDirectory: dir, vstProbe, vstExtensionResolver: () => dir, vstSupervisorFactory: () => supervisor },
    lang: { reply: vstReply },
  });
  t.after(() => h.close());
  await h.call('POST', '/api/sources', { name: 'Stéréo', firstChannel: 1, width: 2 });
  const a = randomUUID(), b = randomUUID(), root = '/api/sources/src-1/inserts/';
  const body = { pluginPath: file, beforeStage: 'mix' };
  const first = await h.call('PUT', root + a, body);
  assert.equal(first.status, 201, JSON.stringify(first.body));
  assert.equal(first.body.status, 'active');
  assert.equal(first.body.directConfirmed, false);
  const { generation } = first.body;
  const controls = root + a + '/controls';
  const read = await h.call('GET', controls + '?generation=' + generation);
  assert.equal(read.status, 200, JSON.stringify(read.body));
  assert.deepEqual(read.body.parameters[0], {index:0, name:'G', unit:'', value:0.5, display:''});
  const changed = await h.call('PUT', controls + '/0', {generation, value:0.75});
  assert.equal(changed.body.parameters[0].value, 0.75);
  assert.equal((await h.call('PUT', controls + '/0', {generation, value:1.5})).status, 400);
  assert.equal((await h.call('PUT', controls + '/1', {generation, value:0})).status, 400);
  assert.equal((await h.call('POST', root + a + '/editor', {generation, visible:true})).status, 204);
  assert.equal((await h.call('GET', controls + '?generation=' + (generation+1))).status, 409);
  assert.equal((await h.call('PUT', root + a, body)).status, 200);
  assert.equal((await h.call('PUT', root + b, body)).status, 201);
  const preset = await h.call('POST', '/api/presets', { name: 'Temporaire' });
  assert.equal(h.presets.get(preset.body.id).content.sources[0].inserts, undefined);
  const inserts = async () => (await h.call('GET', '/api/state')).body.sources[0].inserts;
  const reportAge = age => h.engine.oscListener.emit('message', { address: '/mx/runtime', args: [0,0,0,0,0,48000,48000,64,512,0,'',age] });
  for (const age of [7, 8, 9]) reportAge(age);
  assert.equal(h.engine.state().status, 'running');
  assert.deepEqual((await inserts()).map(i => i.status), ['unresponsive','unresponsive']);
  assert.equal((await h.call('POST', root + a + '/eject', { generation: first.body.generation + 1 })).status, 409);
  assert.deepEqual(ejected, []);
  const eject = await h.call('POST', root + a + '/eject', { generation: first.body.generation });
  assert.equal(eject.status, 200, JSON.stringify(eject.body));
  assert.equal(eject.body.directConfirmed, false);
  assert.deepEqual(ejected, [a + '/' + first.body.generation]);
  reportAge(0);
  assert.deepEqual((await inserts()).map(i => i.status), ['ejected','active']);
  assert.equal((await inserts())[0].directConfirmed, true);
  const second = (await inserts())[1];
  supervisor.emit('state', { instanceId: b + '/' + second.generation, status: 'failed', reason: 'Sortie du processus témoin' });
  assert.equal((await inserts())[1].status, 'failed');
  assert.equal((await h.call('DELETE', root + a)).status, 204);
  assert.equal((await h.call('POST', '/api/presets/' + preset.body.id + '/apply')).status, 200);
  assert.equal(await inserts(), undefined);
  assert.ok(h.engine.log().lines.some(line => line.text.includes('Sortie du processus témoin')));
});

test('éjection pendant une ouverture suspendue, refus de rétablissement puis nouvelle confirmation', async t => {
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'mx-vst-hang-'));
  t.after(() => fs.rm(dir, { recursive: true, force: true }));
  const file = path.join(dir, 'Suspendu.vst3');
  await fs.writeFile(file, '');
  const supervisor = new EventEmitter();
  let release, direct = false;
  supervisor.open = async ({ open }) => {
    await open();
    await new Promise(resolve => {
      release = resolve;
      supervisor.emit('blocked');
    });
  };
  supervisor.eject = async () => {};
  supervisor.dispose = supervisor.close = async () => {};
  const h = await startHarness({
    engineOptions: { vstDirectory: dir, vstProbe, vstExtensionResolver: () => dir, vstSupervisorFactory: () => supervisor },
    lang: { reply: code => vstReply(code, direct) },
  });
  t.after(() => h.close());
  await h.call('POST', '/api/sources', { name: 'Stéréo', firstChannel: 1, width: 2 });
  const root = '/api/sources/src-1/inserts/' + randomUUID();
  const blocked = once(supervisor, 'blocked');
  const opening = h.call('PUT', root, { pluginPath: file, beforeStage: 'mix' });
  await blocked;
  const insert = async () => (await h.call('GET', '/api/state')).body.sources[0].inserts?.[0];
  const { generation, status } = await insert();
  assert.equal(status, 'opening');
  for (const age of [7, 8, 9]) {
    h.engine.oscListener.emit('message', { address: '/mx/runtime', args: [0,0,0,0,0,48000,48000,64,512,0,'',age] });
  }
  assert.equal((await insert()).status, 'unresponsive');
  try {
    const eject = await h.call('POST', root + '/eject', { generation });
    assert.equal(eject.status, 200);
    assert.equal(eject.body.status, 'ejected');
    assert.equal(eject.body.directConfirmed, false);
  } finally {
    release();
  }
  assert.equal((await opening).status, 502);
  assert.equal((await h.call('DELETE', root)).status, 502);
  assert.equal((await insert()).directConfirmed, false);
  assert.equal((await insert()).status, 'ejected');
  direct = true;
  assert.equal((await h.call('DELETE', root)).status, 204);
  assert.equal(await insert(), undefined);
});
