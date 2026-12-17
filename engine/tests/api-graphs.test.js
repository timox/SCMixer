import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { parse } from 'yaml';
import { buildParameterCatalog } from '../src/contract/descriptors.js';
import { startHarness } from './helpers/api-harness.js';
import { defaultSourceProcessing } from '../src/contract/schemas.js';
import { SC_DOC_BASE } from '../src/contract/chains.js';

const here = path.dirname(fileURLToPath(import.meta.url));
const spec = parse(fs.readFileSync(path.join(here, '..', 'openapi.yaml'), 'utf8'));
const SOURCE_ORDER = ['input', 'smoothing', 'inputCompressor', 'eq', 'hp', 'lp', 'pitch', 'bandCompressor', 'mix'];
const names = (stage) => stage.docs.map((d) => d.name);

async function withSource(t, width) {
  const h = await startHarness();
  t.after(() => h.close());
  // Étages fixes présents, comme avant le couloir vide : ces tests portent sur les états et les graphes.
  const created = await h.sourceWithStages({ name: 'Essai', firstChannel: 1, width });
  assert.equal(created.status, 201);
  return { h, id: created.body.id };
}

test('chaque champ publié pour la GUI accepte son PATCH indépendant sur source, bande, Master et Cue', async (t) => {
  const { h, id } = await withSource(t, 2);
  const catalog = (await h.call('GET', '/api/parameters')).body;
  const state = (await h.call('GET', '/api/state')).body;
  const source = state.sources.find((s) => s.id === id);
  async function check(url, descriptor, values, fromResponse) {
    for (const { key } of descriptor.fields) {
      assert.ok(Object.hasOwn(values, key), url + ' ' + key);
      const reply = await h.call('PATCH', url, { [key]: values[key] });
      assert.equal(reply.status, 200, url + ' ' + key + ' ' + JSON.stringify(reply.body.error));
      assert.deepEqual(fromResponse(reply.body), values, url + ' ' + key);
    }
  }
  for (const [stage, descriptor] of Object.entries(catalog.source)) {
    const url = '/api/sources/' + id + '/processing/' + stage;
    if (stage === 'bandCompressor') {
      for (const [band, sub] of Object.entries(descriptor)) {
        if (['ui', 'fields', 'label'].includes(band)) continue;
        await check(url + '/' + band, sub, source.processing[stage][band], (s) => s.processing[stage][band]);
      }
    } else {
      await check(url, descriptor, source.processing[stage], (s) => s.processing[stage]);
    }
  }
  for (const output of ['master', 'cue']) {
    for (const [stage, descriptor] of Object.entries(catalog.output)) {
      await check('/api/outputs/' + output + '/' + stage, descriptor, state.outputs[output][stage], (s) => s[stage]);
    }
  }
});

test('source : étages ordonnés, libellés du catalogue, ordre identique à openapi.yaml', async (t) => {
  const { h, id } = await withSource(t, 2);
  const r = await h.call('GET', `/api/sources/${id}/processing-graph`);
  assert.equal(r.status, 200);
  assert.deepEqual(
    r.body.map((s) => s.stage),
    SOURCE_ORDER,
  );
  assert.deepEqual(spec.components.schemas.SourceGraphStage.properties.stage.enum, SOURCE_ORDER);
  assert.ok(spec.paths['/api/sources/{id}/processing-graph'].get.description.includes(SOURCE_ORDER.join(', ')));
  const catalog = (await h.call('GET', '/api/parameters')).body;
  for (const stage of r.body.filter((s) => s.stage !== 'bandCompressor')) {
    assert.equal(stage.label, catalog.source[stage.stage].label, stage.stage);
  }
  const smoothing = catalog.source.smoothing;
  assert.deepEqual(
    Object.keys(smoothing.implementation.controls).sort(),
    // inserted est structurel (présence du nœud), ce n'est pas un contrôle de la SynthDef.
    smoothing.fields
      .map((field) => field.key)
      .filter((key) => key !== 'inserted')
      .sort(),
  );
  const sourceDefs = fs.readFileSync(new URL('../sc/source-defs.scd', import.meta.url), 'utf8');
  assert.ok(smoothing.implementation.code.startsWith('~mxChannelRoute = {'));
  assert.ok(smoothing.implementation.code.includes('~mxSmoothWave = {'));
  for (const block of smoothing.implementation.code.split('\n\n')) assert.ok(sourceDefs.includes(block));
  assert.ok(smoothing.implementation.code.includes('SOS.ar'));
  assert.equal(smoothing.implementation.functions.filter(({ name }) => name.startsWith('SOS.ar')).length, 2);
  assert.deepEqual(
    smoothing.implementation.calls.find(({ name }) => name === 'SOS.ar'),
    {
      name: 'SOS.ar',
      arguments: ['in', 'a0', 'a1', 'a2', 'b1', 'b2', 'mul', 'add'],
      doc: 'SOS',
    },
  );
  const moog = catalog.source.lp.synthDefs.find(({ id }) => id === 'MoogFF');
  const moogArgs = Object.fromEntries(moog.functions[0].parameters.map((arg) => [arg.name, arg]));
  assert.equal(moogArgs.reset.access, 'action');
  assert.equal(moogArgs.gain.access, 'direct');
  assert.deepEqual(moogArgs.freq.controls, ['freq', 'minHz', 'maxHz']);
  assert.match(moog.code, /MoogFF\.ar\(dry, cutoff/);
  assert.doesNotMatch(moog.code, /RLPF\.ar/);
  const delayed = catalog.output.compressor.synthDefs.find(({ id }) => id === 'CompanderD');
  assert.deepEqual(
    delayed.functions.map(({ name }) => name),
    [
      'DelayN.ar',
      'Compander.ar',
      'Gain et décalage après compression',
      'DC.ar',
      'Impulse.kr',
      'A2K.kr',
      'SendReply.kr',
      'Lag.kr',
      'Commandes du graphe',
    ],
  );
  assert.equal(delayed.functions[0].parameters.find(({ name }) => name === 'maxdelaytime').access, 'fixed');
  assert.ok(catalog.internalSynthDefs.mx_record.implementation.functions.some(({ name }) => name === 'DiskOut.ar'));
  assert.ok(
    catalog.internalSynthDefs['mx_viz_{width}'].implementation.functions.some(
      ({ name }) => name === 'Phasor.ar / BufWr.ar',
    ),
  );
  const { bandCompressor, ...sourceStages } = catalog.source;
  for (const stage of [
    ...Object.values(sourceStages),
    ...Object.values(bandCompressor).filter((stage) => stage.fields),
    ...Object.values(catalog.output),
  ]) {
    const functions = [
      ...(stage.implementation?.functions || []),
      ...(stage.synthDefs || []).flatMap((model) => model.functions),
    ];
    const args = functions.flatMap(({ parameters }) => parameters);
    assert.ok(args.length > 0, stage.label);
    assert.ok(
      args.every(({ impact }) => impact),
      stage.label,
    );
    const covered = [
      ...new Set([...args.flatMap(({ controls }) => controls), ...Object.keys(stage.implementation?.controls || {})]),
    ];
    // inserted est structurel (présence du nœud) : ni contrôle ni argument d'une fonction DSP.
    assert.deepEqual(
      covered.filter((key) => key !== 'inserted').sort(),
      [...stage.fields, ...(stage.laneFields ?? [])]
        .map(({ key }) => key)
        .filter((key) => key !== 'inserted')
        .sort(),
      stage.label,
    );
    for (const implementation of [stage.implementation, ...(stage.synthDefs || [])].filter(Boolean)) {
      assert.ok(implementation.calls.length > 0, stage.label);
      for (const call of implementation.calls) {
        assert.ok(call.name && Array.isArray(call.arguments));
        assert.ok(call.doc === null || /^[\w_]+$/.test(call.doc));
      }
    }
  }
  const hpf = catalog.output.infraHpf.implementation.calls.find(({ name }) => name === 'HPF.ar');
  assert.deepEqual(hpf.arguments, ['in', 'freq', 'mul', 'add']);
  assert.equal(r.body.find((s) => s.stage === 'bandCompressor').label, 'Compresseur multibande');
  assert.equal((await h.call('GET', '/api/sources/src-99/processing-graph')).status, 404);
});

test('source : états selon les réglages (défauts puis modifications)', async (t) => {
  const { h, id } = await withSource(t, 2);
  const enabled = async () =>
    Object.fromEntries(
      (await h.call('GET', `/api/sources/${id}/processing-graph`)).body.map((s) => [s.stage, s.enabled]),
    );
  // Réglages d'une source aux étages présents (withSource), filtres exceptés.
  const d = defaultSourceProcessing();
  for (const stage of ['smoothing', 'inputCompressor', 'eq', 'pitch', 'bandCompressor']) d[stage].inserted = true;
  assert.deepEqual(await enabled(), {
    input: true,
    smoothing: false,
    inputCompressor: !d.inputCompressor.bypass,
    eq: true,
    hp: d.hp.enabled,
    lp: d.lp.enabled,
    pitch: d.pitch.blend > -1,
    bandCompressor: ['low', 'mid', 'high'].some((b) => !d.bandCompressor[b].bypass),
    mix: !d.mix.mute,
  });
  assert.equal(
    (await h.call('PUT', `/api/sources/${id}/processing/hp`, { ...d.hp, inserted: true, enabled: true })).status,
    200,
  );
  assert.equal(
    (await h.call('PUT', `/api/sources/${id}/processing/smoothing`, { ...d.smoothing, enabled: true, amount: 0.3 }))
      .status,
    200,
  );
  assert.equal(
    (
      await h.call('PUT', `/api/sources/${id}/processing/bandCompressor/mid`, {
        ...d.bandCompressor.mid,
        bypass: false,
      })
    ).status,
    200,
  );
  assert.equal((await h.call('PUT', `/api/sources/${id}/processing/mix`, { ...d.mix, mute: true })).status, 200);
  const after = await enabled();
  assert.equal(after.hp, true);
  assert.equal(after.smoothing, true);
  assert.equal(after.bandCompressor, true);
  assert.equal(after.mix, false);
});

test('source : documentation selon le modèle de filtre et la largeur', async (t) => {
  const { h, id } = await withSource(t, 1);
  const graph = async () =>
    Object.fromEntries((await h.call('GET', `/api/sources/${id}/processing-graph`)).body.map((s) => [s.stage, s]));
  const d = defaultSourceProcessing();
  let g = await graph();
  assert.deepEqual(names(g.lp), [d.lp.model, 'Lag']);
  assert.deepEqual(names(g.mix), ['Pan2', 'Lag']);
  assert.deepEqual(names(g.eq), ['Select', 'BLowShelf', 'BPeakEQ', 'BHiShelf', 'SOS', 'Lag']);
  assert.equal((await h.call('PUT', `/api/sources/${id}/processing/lp`, { ...d.lp, model: 'MoogFF' })).status, 200);
  assert.equal((await h.call('PATCH', `/api/sources/${id}`, { width: 4 })).status, 200);
  g = await graph();
  assert.equal(g.lp.requestedModel, 'MoogFF');
  assert.equal(g.lp.loadedModel, null);
  assert.deepEqual(names(g.lp), ['MoogFF', 'Lag']);
  assert.deepEqual(names(g.mix), ['Mix', 'Balance2', 'Lag']);
  await h.call('PATCH', `/api/sources/${id}/processing/mix`, { useSplay: true });
  assert.deepEqual(names((await graph()).mix), ['Splay', 'Balance2', 'Lag']);
  for (const stage of Object.values(g)) {
    for (const entry of stage.docs) assert.equal(entry.url, `${SC_DOC_BASE}${entry.name}.html`);
  }
});

test('sortie : libellés et documentation du compresseur selon le modèle ; UGen local sans lien', async (t) => {
  const h = await startHarness({ lang: { faustRMS: true } });
  t.after(() => h.close());
  let g = (await h.call('GET', '/api/outputs/master/processing-graph')).body;
  assert.deepEqual(
    g.map((s) => s.label),
    ['Passe-haut infra', 'Passe-haut latéral', 'Égaliseur', 'Volume', 'Écrêteur', 'Compresseur', 'Limiteur'],
  );
  assert.deepEqual(names(g.find((s) => s.stage === 'limiter')), ['Limiter', 'Lag']);
  const comp = (await h.call('GET', '/api/state')).body.outputs.master.compressor;
  assert.equal((await h.call('PUT', '/api/outputs/master/compressor', { ...comp, model: 'CompanderD' })).status, 200);
  g = (await h.call('GET', '/api/outputs/master/processing-graph')).body;
  assert.deepEqual(names(g.find((s) => s.stage === 'compressor')), ['CompanderD', 'Compander', 'DelayN', 'Lag']);
  assert.equal((await h.call('PUT', '/api/outputs/master/compressor', { ...comp, model: 'FaustRMS' })).status, 200);
  g = (await h.call('GET', '/api/outputs/master/processing-graph')).body;
  assert.deepEqual(
    g.find((s) => s.stage === 'compressor').docs.find((d) => d.name === 'MixetteFaustRMS'),
    { name: 'MixetteFaustRMS', url: null },
  );
});

test('PATCH concurrents : volume et coupure restent confirmés dans les deux ordres', async (t) => {
  const { h, id } = await withSource(t, 2);
  const url = `/api/sources/${id}/processing/mix`;
  const initial = defaultSourceProcessing().mix;
  for (const changes of [
    [{ volume: 0.2 }, { mute: true }],
    [{ mute: true }, { volume: 0.2 }],
  ]) {
    assert.equal((await h.call('PUT', url, initial)).status, 200);
    const results = await Promise.all(changes.map((body) => h.call('PATCH', url, body)));
    assert.deepEqual(
      results.map((result) => result.status),
      [200, 200],
    );
    const expected = { ...initial, volume: 0.2, mute: true };
    for (const rejected of [{ volume: 9 }, { other: 1 }, {}, []]) {
      assert.equal((await h.call('PATCH', url, rejected)).status, 400);
    }
    const state = await h.call('GET', '/api/state');
    assert.deepEqual(state.body.sources.find((source) => source.id === id).processing.mix, expected);
  }
  assert.equal((await h.call('PUT', url, { mute: false })).status, 400);
});

test('PATCH partiel pour une bande et une sortie : validation de la configuration fusionnée', async (t) => {
  const { h, id } = await withSource(t, 2);
  const band = `/api/sources/${id}/processing/bandCompressor/crossover`;
  const old = defaultSourceProcessing().bandCompressor.crossover;
  assert.equal((await h.call('PATCH', band, { lowMidFreq: 300 })).status, 200);
  assert.equal((await h.call('PATCH', band, { midHighFreq: 299 })).status, 400);
  const state = await h.call('GET', '/api/state');
  assert.deepEqual(state.body.sources.find((s) => s.id === id).processing.bandCompressor.crossover, {
    ...old,
    lowMidFreq: 300,
  });
  const result = await h.call('PATCH', '/api/outputs/cue/mix', { volume: 0.31 });
  assert.equal(result.status, 200);
  assert.deepEqual(result.body.mix, { ...state.body.outputs.cue.mix, volume: 0.31 });
});

test('commande de couloir liée aux deux arguments du détecteur', () => {
  const compressor = buildParameterCatalog().source.inputCompressor;
  assert.deepEqual(
    compressor.implementation.functions.flatMap((fn) =>
      fn.parameters.filter((p) => p.controls.includes('sidechainSourceId')).map((p) => fn.name + '.' + p.name),
    ),
    ['InFeedback.ar.bus', 'Select.ar.which'],
  );
});
