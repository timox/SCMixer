import test from 'node:test';
import assert from 'node:assert/strict';
import { startHarness } from './helpers/api-harness.js';
import { setOutputStage } from '../src/session/session-model.js';

test('un modèle chargé vient du graphe et peut différer du modèle demandé', async (t) => {
  let observed = [];
  const h = await startHarness({
    lang: {
      reply: (code) => (code.includes('~mxProcessingModelSnapshot') ? JSON.stringify(observed) : undefined),
    },
  });
  t.after(() => h.close());
  const {
    body: { id, processing },
  } = await h.call('POST', '/api/sources', { name: 'Essai', firstChannel: 1, width: 2 });
  const settings = { ...processing.lp, model: 'MoogFF', inserted: true };
  assert.equal((await h.call('PUT', `/api/sources/${id}/processing/lp`, settings)).status, 200);
  const read = async () =>
    (await h.call('GET', `/api/sources/${id}/processing-graph`)).body.find(({ stage }) => stage === 'lp');
  assert.equal((await read()).requestedModel, 'MoogFF');
  assert.equal((await read()).loadedModel, null);
  observed = [[id, 'lp', 'mx_lpBLowPass_2']];
  assert.equal((await read()).loadedModel, 'BLowPass');
  observed = [[id, 'lp', 'mx_lpMoogFF_2']];
  assert.equal((await read()).loadedModel, 'MoogFF');
  await h.engine.stop();
  assert.equal((await read()).loadedModel, null);
});

for (const failure of ['commande refusée', 'écriture refusée', 'rétablissement refusé']) {
  test(`une mutation échouée conserve la session précédente (${failure})`, async (t) => {
    let armed = false;
    const h = await startHarness({
      lang: {
        reject: (code) => {
          if (!armed || failure === 'écriture refusée') return undefined;
          if (code.includes('~mxSync.')) return failure === 'rétablissement refusé' ? failure : undefined;
          if (code.includes('~mxOutputApply.')) return failure;
          return undefined;
        },
      },
    });
    t.after(() => h.close());
    const before = h.engine.session();
    const persistedBefore = h.store.load();
    const save = h.store.save.bind(h.store);
    if (failure === 'écriture refusée')
      h.store.save = () => {
        throw new Error(failure);
      };
    const count = h.langs[0].commands().length;
    armed = true;
    await assert.rejects(
      h.engine.mutate((session) => ({
        session: setOutputStage(session, 'master', 'limiter', { inserted: true, enabled: true }, true),
      })),
      /refusée|refusé/,
    );
    h.store.save = save;
    assert.deepEqual(h.engine.session(), before);
    assert.deepEqual(h.store.load(), persistedBefore);
    const commands = h.langs[0].commands().slice(count);
    assert.equal(commands.length, 2);
    const [attempted, restored] = commands;
    assert.ok(attempted.includes('~mxOutputApply.(\\master'));
    assert.ok(attempted.includes('op: \\create, key: \\limiter'));
    assert.ok(restored.includes('~mxOutputApply.(\\master'));
    assert.ok(restored.includes('op: \\keep, keys:'));
    assert.doesNotMatch(restored, /\\limiter/);
    assert.doesNotMatch(restored, /~mxLinkNativeMeters/);
    assert.ok(h.langs[0].commands().at(-1).includes('~mxSync.(~mxServer)'));
    assert.equal(h.engine.state().status, failure === 'rétablissement refusé' ? 'failed' : 'running');
  });
}

test('un preset interrompu rétablit les sources précédentes et reste applicable', async (t) => {
  let interrupt = false;
  const h = await startHarness({
    lang: {
      reject: (code) =>
        interrupt && code.includes('~mxRemoveSource.') && !code.includes('~mxSync.') ? 'preset interrompu' : undefined,
    },
  });
  t.after(() => h.close());
  const { body: target } = await h.call('POST', '/api/sources', { name: 'Preset', firstChannel: 1, width: 2 });
  const filter = { ...target.processing.lp, model: 'MoogFF', inserted: true };
  await h.call('PUT', `/api/sources/${target.id}/processing/lp`, filter);
  const { body: preset } = await h.call('POST', '/api/presets', { name: 'Avec MoogFF' });
  await h.call('DELETE', `/api/sources/${target.id}`);
  const { body: current } = await h.call('POST', '/api/sources', { name: 'Session', firstChannel: 3, width: 2 });
  const before = h.engine.session();
  const apply = () => h.call('POST', `/api/presets/${preset.id}/apply`);
  interrupt = true;
  assert.equal((await apply()).status, 502);
  const rollback = h.langs[0].commands().at(-1);
  assert.ok(rollback.includes(`~mxRemoveSource.("${target.id}")`));
  assert.ok(rollback.includes(`~mxAddSource.("${current.id}"`));
  assert.deepEqual(h.store.load(), before);
  assert.deepEqual(h.engine.session(), before);
  interrupt = false;
  assert.equal((await apply()).body.sources[0].processing.lp.model, 'MoogFF');
  assert.equal((await h.call('POST', '/api/engine/restart')).status, 200);
  assert.equal((await h.call('GET', '/api/state')).body.sources[0].processing.lp.model, 'MoogFF');
});
