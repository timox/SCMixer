import test from 'node:test';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import path from 'node:path';
import { newCircuit } from '../src/session/circuit-model.js';
import { insertHostEffect } from '../src/session/host-model.js';
import { auditionPlan, changeCode, startCode } from '../src/sc/circuit-audition.js';
import { startHarness } from './helpers/api-harness.js';

const files = { host: path.resolve('basse.wav'), key: path.resolve('kick.wav'), channels: 0 };
const circuit = () => newCircuit('vst3', undefined, undefined, { withTransit: true });

test('Écoute VST3 locale, deux fichiers indépendants et aucun changement de session', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const content = circuit();
  insertHostEffect(content, content.lanes[2], 'inputCompressor', 2);
  const { id } = h.presets.insert('Test', content);
  const client = randomUUID();
  const post = (action, params = {}) =>
    h.call('POST', '/api/models/' + id + '/audition', { action, client, ...params });
  const session = structuredClone(h.engine.session());
  assert.equal((await post('start', { ...files, host: 'relative.wav' })).status, 400);
  const reply = await post('start', files);
  assert.equal(reply.status, 204, JSON.stringify(reply));
  const command = h.langs.at(-1).commands().at(-1);
  assert.match(command, /~mxAuditionStart/);
  assert.ok(command.includes('basse.wav') && command.includes('kick.wav'));
  assert.equal((await post('stop', { client: randomUUID() })).status, 409);
  assert.equal((await post('key', { connected: false })).status, 204);
  assert.ok(h.langs.at(-1).commands().at(-1).includes('~mxAuditionKey.(0)'));
  assert.equal((await post('stop')).status, 204);
  assert.match(h.langs.at(-1).commands().at(-1), /~mxAuditionStop/);
  assert.deepEqual(h.engine.session(), session);
});

test('Les réglages Faust changent en place et un nouveau routage demande une relance', () => {
  const content = circuit();
  const step = insertHostEffect(content, content.lanes[2], 'faust.lowend', 2);
  const initial = auditionPlan(content);
  assert.throws(() => startCode(initial, files), /auxiliaire/);
  step.values.threshold = -36;
  const next = auditionPlan(content);
  assert.match(changeCode(initial, next), /~mxAuditionSet.*threshold,-36/);
  assert.equal(changeCode(next, next), '');
  insertHostEffect(content, content.lanes[2], 'inputCompressor', 2);
  assert.throws(() => changeCode(next, auditionPlan(content)), /Relancez/);
});
