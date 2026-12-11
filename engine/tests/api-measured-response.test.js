import test from 'node:test';
import assert from 'node:assert/strict';
import { startHarness } from './helpers/api-harness.js';
import { excitation } from '../src/runtime/impulse-spectrum.js';

test('mesure hors ligne : état du moteur, cible et validation des aperçus', async (t) => {
  const h = await startHarness({ running: false });
  t.after(() => h.close());
  for (const [path, status] of [
    ['/api/outputs/master/response', 409],
    ['/api/sources/src-999/response', 404],
    ['/api/outputs/inconnue/response', 404],
    ['/api/outputs/master/response?points=1', 400],
  ]) {
    assert.equal((await h.call('GET', path)).status, status);
  }
  assert.equal(
    (await h.call('POST', '/api/outputs/master/response/preview', { overrides: { mix: { volume: -4 } } })).status,
    422,
  );
});

test('la mesure partage le rendu, conserve la session et invalide seulement la sortie modifiée', async (t) => {
  let renders = 0;
  const h = await startHarness({
    engineOptions: {
      impulseRenderer: async ({ sampleRate }) => {
        renders++;
        return excitation(true, sampleRate);
      },
    },
  });
  t.after(() => h.close());
  const changes = [];
  h.engine.on('response.changed', (data) => changes.push(data));
  const path = '/api/outputs/master/response';
  const [a, b] = await Promise.all([h.call('GET', path), h.call('GET', path + '?points=32')]);
  assert.equal(a.status, 200, JSON.stringify(a.body));
  assert.equal(b.body.points.length, 32);
  assert.equal(a.body.neutral, true);
  assert.equal(renders, 1);
  const snapshot = h.engine.session();
  const preview = await h.call('POST', path + '/preview', { overrides: { mix: { volume: 0.6 } } });
  assert.equal(preview.status, 200);
  assert.deepEqual(h.engine.session(), snapshot);
  assert.equal(renders, 2);
  assert.equal((await h.call('PATCH', '/api/outputs/master/mix', { volume: 0.8 })).status, 200);
  assert.deepEqual(
    changes.map((c) => c.target),
    ['master'],
  );
  const next = await h.call('GET', path);
  assert.ok(next.body.revision > a.body.revision);
  assert.equal(renders, 3);
});

test('l’aperçu isolé de l’EQ publie ses contributions et les réglages restent identiques', async (t) => {
  const h = await startHarness();
  t.after(() => h.close());
  const session = h.engine.session(),
    path = '/api/outputs/master/processing-graph/response';
  const confirmed = await h.call('GET', path + '?stage=eq');
  const draft = await h.call('POST', path + '/preview', { stage: 'eq', points: 64, overrides: { eq: { low: 0.75 } } });
  assert.equal(draft.status, 200, JSON.stringify(draft.body));
  assert.equal(draft.body.points.length, 64);
  assert.ok(
    draft.body.markers.find((m) => m.key === 'low').db > confirmed.body.markers.find((m) => m.key === 'low').db,
  );
  assert.deepEqual(h.engine.session(), session);
});
