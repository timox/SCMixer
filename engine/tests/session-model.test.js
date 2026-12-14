import test from 'node:test';
import assert from 'node:assert/strict';
import {
  emptySession,
  addSource,
  patchSource,
  removeSource,
  setSourceStage,
  setSourceBand,
  resetSourceStage,
  resetSourceBand,
  resetSource,
  resetOutputStage,
  resetOutput,
  resetAllProcessing,
  setOutputStage,
  copyMasterToCue,
  replaceSessionContent,
  validateChannels,
} from '../src/session/session-model.js';
import { Session, defaultSourceProcessing, defaultOutput } from '../src/contract/schemas.js';
import { storedSession } from '../src/session/session-lanes.js';

const content = (session, extra = {}) => ({ ...storedSession(session), ...extra });

const deepFreeze = (o) => {
  if (o && typeof o === 'object' && !Object.isFrozen(o)) {
    Object.freeze(o);
    Object.values(o).forEach(deepFreeze);
  }
  return o;
};

const withAB = () => {
  let s = emptySession();
  ({ session: s } = addSource(s, { name: 'A', firstChannel: 1, width: 2 }));
  ({ session: s } = addSource(s, { name: 'B', firstChannel: 3, width: 2 }));
  return s;
};

test('charger un preset reprend ses couloirs et leurs destinations ; les révisions continuent', () => {
  const session = withAB();
  const preset = content(session);
  const lane = preset.lanes.find((entry) => entry.sourceId === preset.sources[0].id);
  lane.destinations = [{ kind: 'lane', laneId: 'lane-master', levelDb: -3, mute: true }];
  const restored = replaceSessionContent(session, preset);
  const restoredLane = restored.lanes.find((entry) => entry.id === lane.id);
  assert.deepEqual(restoredLane.destinations, lane.destinations);
  assert.equal(restoredLane.revision, lane.revision + 1);
  assert.equal(restored.sources[0].processing.mix.cue, 0, 'le départ Cue est lu dans les destinations');
});

test('le départ Cue n’existe que comme destination du couloir', () => {
  let s = withAB();
  s = setSourceStage(s, 'src-1', 'mix', { cue: 0.5 }, true);
  const lane = s.lanes.find((l) => l.sourceId === 'src-1');
  const cue = lane.destinations.find((d) => d.laneId === 'lane-cue');
  assert.equal(cue.mute, false);
  assert.ok(Math.abs(cue.levelDb - 20 * Math.log10(0.5)) < 1e-9);
  assert.equal(s.sources[0].processing.mix.cue, 0.5);
  assert.equal('cue' in lane.steps.find((st) => st.stage === 'mix').settings, false);
  assert.equal('processing' in storedSession(s).sources[0], false);
});

test('emptySession est une Session valide', () => {
  const s = emptySession();
  assert.doesNotThrow(() => Session.parse(storedSession(s)));
  assert.equal(s.nextSourceSeq, 1);
  assert.deepEqual(s.sources, []);
});

test('ids src-<n> jamais réutilisés', () => {
  let s = emptySession();
  ({ session: s } = addSource(s, { name: 'A', firstChannel: 1, width: 2 }));
  s = removeSource(s, 'src-1');
  const { source } = addSource(s, { name: 'B', firstChannel: 1, width: 2 });
  assert.equal(source.id, 'src-2');
});

test('addSource applique le traitement par défaut', () => {
  const { source } = addSource(emptySession(), { name: 'A', firstChannel: 1, width: 2 });
  assert.deepEqual(source.processing, defaultSourceProcessing());
});

test('deux sources peuvent partager un canal', () => {
  const { session } = addSource(emptySession(), { name: 'A', firstChannel: 1, width: 4 });
  assert.doesNotThrow(() => addSource(session, { name: 'B', firstChannel: 4, width: 1 }));
});

test('limite 256', () => {
  assert.doesNotThrow(() => addSource(emptySession(), { name: 'A', firstChannel: 255, width: 2 }));
  assert.throws(() => addSource(emptySession(), { name: 'A', firstChannel: 256, width: 2 }), {
    code: 'CHANNEL_LIMIT',
    status: 400,
  });
});

test('création invalide → VALIDATION', () => {
  assert.throws(() => addSource(emptySession(), { name: 42, firstChannel: 1, width: 2 }), { code: 'VALIDATION' });
  assert.throws(() => addSource(emptySession(), { name: 'A', firstChannel: 0, width: 2 }), { code: 'VALIDATION' });
  assert.throws(() => addSource(emptySession(), { name: 'A', firstChannel: 1, width: 2, x: 1 }), {
    code: 'VALIDATION',
  });
});

test('patch de largeur revalide les canaux', () => {
  const s = withAB();
  assert.doesNotThrow(() => patchSource(s, 'src-1', { width: 3 }));
  assert.throws(() => patchSource(s, 'src-2', { width: 256 }), { code: 'CHANNEL_LIMIT' });
  const ok = patchSource(s, 'src-1', { name: 'Z' });
  assert.equal(ok.sources[0].name, 'Z');
});

test('patch vide ou invalide → VALIDATION, id inconnu → NOT_FOUND', () => {
  const s = withAB();
  assert.throws(() => patchSource(s, 'src-1', {}), { code: 'VALIDATION' });
  assert.throws(() => patchSource(s, 'src-1', { id: 'x' }), { code: 'VALIDATION' });
  assert.throws(() => patchSource(s, 'src-9', { name: 'Z' }), { code: 'NOT_FOUND', status: 404 });
  assert.throws(() => removeSource(s, 'src-9'), { code: 'NOT_FOUND' });
});

test('id inconnu → NOT_FOUND', () => {
  assert.throws(() => setSourceStage(emptySession(), 'src-9', 'eq', { low: 0.5, mid: 0.5, high: 0.5 }), {
    code: 'NOT_FOUND',
  });
});

test('setSourceStage valide la valeur et le nom d’étage', () => {
  const s = withAB();
  const out = setSourceStage(s, 'src-1', 'eq', { ...defaultSourceProcessing().eq, low: 0.8 });
  assert.equal(out.sources[0].processing.eq.low, 0.8);
  assert.throws(() => setSourceStage(s, 'src-1', 'eq', { ...defaultSourceProcessing().eq, low: 2 }), {
    code: 'VALIDATION',
  });
  assert.throws(() => setSourceStage(s, 'src-1', 'bogus', {}), { code: 'VALIDATION' });
  assert.throws(() => setSourceStage(s, 'src-1', 'bandCompressor', {}), { code: 'VALIDATION' });
});

test('setSourceBand', () => {
  const s = withAB();
  const band = { ...defaultSourceProcessing().bandCompressor.mid, slopeAbove: 0.125 };
  const out = setSourceBand(s, 'src-2', 'mid', band);
  assert.equal(out.sources[1].processing.bandCompressor.mid.slopeAbove, 0.125);
  const crossover = { ...defaultSourceProcessing().bandCompressor.crossover, lowMidFreq: 300 };
  assert.equal(
    setSourceBand(s, 'src-2', 'crossover', crossover).sources[1].processing.bandCompressor.crossover.lowMidFreq,
    300,
  );
  assert.throws(() => setSourceBand(s, 'src-2', 'crossover', band), { code: 'VALIDATION' });
  assert.throws(() => setSourceBand(s, 'src-2', 'mid', { ...band, ratio: 4 }), { code: 'VALIDATION' });
  assert.throws(() => setSourceBand(s, 'src-2', 'x', band), { code: 'VALIDATION' });
  assert.throws(() => setSourceBand(s, 'src-2', 'mid', { ...band, slopeAbove: 99 }), { code: 'VALIDATION' });
});

test('resetSourceStage : tout étage de source', () => {
  let s = withAB();
  s = setSourceStage(s, 'src-1', 'hp', { ...defaultSourceProcessing().hp, enabled: true, freq: 0.7 });
  const r = resetSourceStage(s, 'src-1', 'hp');
  assert.deepEqual(r.sources[0].processing.hp, defaultSourceProcessing().hp);
  for (const stage of ['mix', 'input', 'inputCompressor', 'eq', 'lp', 'pitch']) {
    assert.deepEqual(
      resetSourceStage(s, 'src-1', stage).sources[0].processing[stage],
      defaultSourceProcessing()[stage],
    );
  }
  assert.throws(() => resetSourceStage(s, 'src-1', 'bandCompressor'), { code: 'VALIDATION' });
  assert.throws(() => resetSourceStage(s, 'src-9', 'hp'), { code: 'NOT_FOUND' });
});

test('resetSourceBand, resetSource, resetOutputStage, resetOutput, resetAllProcessing', () => {
  const band = { ...defaultSourceProcessing().bandCompressor.low, bypass: false };
  let s = setSourceBand(withAB(), 'src-1', 'low', band);
  s = setSourceStage(s, 'src-2', 'mix', { ...defaultSourceProcessing().mix, volume: 0.1 });
  s = setOutputStage(s, 'cue', 'mix', { ...defaultOutput().mix, volume: 0.3 });
  s = setOutputStage(s, 'cue', 'eq', { ...defaultOutput().eq, low: 0.2 });
  assert.deepEqual(resetSourceBand(s, 'src-1', 'low').sources[0].processing, defaultSourceProcessing());
  assert.throws(() => resetSourceBand(s, 'src-1', 'top'), { code: 'VALIDATION' });
  assert.deepEqual(resetSource(s, 'src-2').sources[1].processing, defaultSourceProcessing());
  assert.equal(resetSource(s, 'src-2').sources[0].processing.bandCompressor.low.bypass, false);
  const cue = resetOutputStage(s, 'cue', 'eq').outputs.cue;
  assert.deepEqual(cue.eq, defaultOutput().eq);
  assert.equal(cue.mix.volume, 0.3);
  assert.deepEqual(resetOutput(s, 'cue').outputs.cue, defaultOutput());
  assert.throws(() => resetOutput(s, 'side'), { code: 'NOT_FOUND' });
  assert.throws(() => resetOutputStage(s, 'cue', 'nope'), { code: 'VALIDATION' });
  const all = resetAllProcessing(s);
  assert.deepEqual(
    all.sources.map((x) => [x.id, x.name, x.firstChannel, x.width]),
    s.sources.map((x) => [x.id, x.name, x.firstChannel, x.width]),
  );
  for (const x of all.sources) assert.deepEqual(x.processing, defaultSourceProcessing());
  assert.deepEqual(all.outputs, { master: defaultOutput(), cue: defaultOutput() });
  assert.deepEqual(all.outputChannels, s.outputChannels);
  assert.equal(all.nextSourceSeq, s.nextSourceSeq);
});

test('setOutputStage', () => {
  const s = emptySession();
  const out = setOutputStage(s, 'master', 'eq', { ...defaultOutput().eq, low: 0.2 });
  assert.equal(out.outputs.master.eq.low, 0.2);
  assert.equal(out.outputs.cue.eq.low, 0.5);
  assert.throws(() => setOutputStage(s, 'x', 'eq', { ...defaultOutput().eq, low: 0.2 }), { code: 'NOT_FOUND' });
  assert.throws(() => setOutputStage(s, 'cue', 'bogus', {}), { code: 'VALIDATION' });
  assert.throws(
    () => setOutputStage(s, 'cue', 'limiter', { ...defaultOutput().limiter, enabled: true, ceilingDb: 5 }),
    { code: 'VALIDATION' },
  );
});

test('copyMasterToCue copie tous les étages', () => {
  let s = setOutputStage(emptySession(), 'master', 'eq', { ...defaultOutput().eq, low: 0.8 });
  s = setOutputStage(s, 'master', 'limiter', { ...defaultOutput().limiter, enabled: true, ceilingDb: -3 });
  const c = copyMasterToCue(s);
  assert.deepEqual(c.outputs.cue, c.outputs.master);
  assert.equal(c.outputs.cue.eq.low, 0.8);
  assert.notEqual(c.outputs.cue, c.outputs.master);
});

test('validateChannels', () => {
  const s = withAB();
  assert.doesNotThrow(() => validateChannels(s.sources));
  assert.throws(() => validateChannels([s.sources[0], { ...s.sources[1], firstChannel: 2 }]), { code: 'VALIDATION' });
});

test('replaceSessionContent', () => {
  const s = withAB();
  const other = withAB();
  const r = replaceSessionContent(emptySession(), content(other, { nextSourceSeq: 3 }));
  assert.equal(r.sources.length, 2);
  assert.equal(r.nextSourceSeq, 3);
  const keep = replaceSessionContent(s, content(emptySession(), { nextSourceSeq: 1 }));
  assert.equal(keep.nextSourceSeq, 3);
  const wide = content(s, { nextSourceSeq: 3 });
  wide.sources[0] = { ...wide.sources[0], width: 9 };
  assert.throws(() => replaceSessionContent(s, wide), { code: 'VALIDATION' });
  const orphan = content(s, { nextSourceSeq: 3 });
  orphan.lanes = orphan.lanes.filter((l) => l.sourceId !== 'src-1');
  assert.throws(() => replaceSessionContent(s, orphan), { code: 'VALIDATION' });
  assert.throws(() => replaceSessionContent(s, content(s, { nextSourceSeq: 0 })), { code: 'VALIDATION' });
  assert.throws(() => replaceSessionContent(s, { ...content(s), sources: s.sources }), { code: 'VALIDATION' });
});

test('les opérations ne mutent pas l’entrée', () => {
  const s = deepFreeze(withAB());
  const band = defaultSourceProcessing().bandCompressor.low;
  assert.doesNotThrow(() => {
    addSource(s, { name: 'C', firstChannel: 5, width: 1 });
    patchSource(s, 'src-1', { name: 'Q' });
    removeSource(s, 'src-1');
    setSourceStage(s, 'src-1', 'pitch', { ...defaultSourceProcessing().pitch, semitones: 3 });
    setSourceBand(s, 'src-1', 'low', band);
    resetSourceStage(s, 'src-1', 'lp');
    resetSourceBand(s, 'src-1', 'mid');
    resetSource(s, 'src-1');
    resetOutputStage(s, 'master', 'eq');
    resetOutput(s, 'cue');
    resetAllProcessing(s);
    setOutputStage(s, 'cue', 'mix', { ...defaultOutput().mix, volume: 0.3 });
    copyMasterToCue(s);
    replaceSessionContent(s, content(s, { nextSourceSeq: 9 }));
  });
  assert.deepEqual(defaultOutput(), s.outputs.master);
});

test('écrêteur doux historique et réglage explicite conservés au chargement du preset', () => {
  const session = withAB();
  for (const startPct of [undefined, 0, 80, 100]) {
    const preset = content(session);
    const lane = preset.lanes.find((l) => l.kind === 'source');
    const settings = { thresholdDb: -6, soft: true, oversample: false };
    if (startPct !== undefined) settings.startPct = startPct;
    lane.steps.splice(-1, 0, {
      id: 'legacy-clip',
      type: 'processing',
      stage: 'laneClip',
      model: 'laneClip',
      custom: true,
      bypass: false,
      settings,
    });
    const restored = replaceSessionContent(session, preset);
    const clip = restored.lanes.find((l) => l.id === lane.id).steps.find((s) => s.id === 'legacy-clip');
    assert.deepEqual(clip.settings, { ...settings, startPct: startPct ?? 0 });
  }
});
