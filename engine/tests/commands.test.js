import test from 'node:test';
import assert from 'node:assert/strict';
import {
  toScEvent,
  addSourceCode,
  removeSourceCode,
  resetMoogCode,
  applySessionCode,
  ensureWidthCode,
  replaceSourceCode,
  sourceLaneCode,
  outputLaneCode,
  outputConvergeCode,
} from '../src/sc/commands.js';
import {
  emptySession,
  addSource as addSourceTo,
  setSourceStage,
  setOutputStage,
  setSourcePresence,
  OPTIONAL_SOURCE_STAGES,
} from '../src/session/session-model.js';
import { defaultSourceProcessing, defaultOutput } from '../src/contract/schemas.js';
import { laneSpectrumCode } from '../src/sc/commands.js';
import { ANALYZER_BANDS_HZ } from '../src/contract/analyzer.js';

// Source dont les étages fixes sont présents (filtres exceptés), comme avant le couloir vide.
const withStages = (session) =>
  OPTIONAL_SOURCE_STAGES.filter((stage) => !['hp', 'lp'].includes(stage)).reduce(
    (s, stage) => setSourcePresence(s, 'src-1', stage, true),
    session,
  );
const fullSource = () => withStages(addSourceTo(emptySession(), { name: 'A', firstChannel: 1, width: 2 }).session);

const source = (id, name) => ({ id, name, firstChannel: 1, width: 2, processing: defaultSourceProcessing() });

test('identifiants, sorties et étages invalides lèvent', () => {
  assert.throws(() => removeSourceCode('src-1; 1'));
  assert.throws(() => resetMoogCode('src-x'));
  assert.throws(() => outputConvergeCode(emptySession(), 'main'));
});

test('booléens en 0/1, modèles en symboles, négatifs valides', () => {
  assert.equal(
    toScEvent({ enabled: true, model: 'RHPF', freq: 0.2, add: -0.5 }),
    '(enabled: 1, model: \\RHPF, freq: 0.2, add: -0.5)',
  );
  assert.equal(toScEvent({ a: false }), '(a: 0)');
});

test('nombres non finis et valeurs inconnues lèvent', () => {
  assert.throws(() => toScEvent({ a: NaN }));
  assert.throws(() => toScEvent({ a: Infinity }));
  assert.throws(() => toScEvent({ a: 'x"; 1' }));
  assert.throws(() => toScEvent({ 'a b': 1 }));
  assert.throws(() => toScEvent({ a: null }));
});

test('multibande : une SynthDef, contrôles préfixés par le groupe', () => {
  const session = fullSource();
  const code = sourceLaneCode(session, emptySession());
  assert.match(
    code,
    /key: \\dyn, def: \\dyn, controls: \(lowThresholdDb: -20, lowSlopeBelow: 1, lowSlopeAbove: 0\.25, lowAttackMs: 10, /,
  );
  assert.match(code, /crossoverLowMidFreq: 250/);
});

test("étages à une seule SynthDef : champ seul ; étages de la SynthDef d'entrée et de sortie : préfixés", () => {
  const session = fullSource();
  const code = sourceLaneCode(session, emptySession());
  assert.match(code, /key: \\inputCompressor, def: \\inputCompressor, controls: \(thresholdDb: -20, slopeBelow: 1, /);
  assert.match(code, /key: \\input, def: \\in, controls: \(mul: 1, add: 0, controlLag: 0\)/);
  assert.match(code, /key: \\inputGain, def: \\inputGain, controls: \(gain: 1, dcBlock: 0, controlLag: 0\)/);
  assert.match(code, /key: \\pitch, def: \\pitch, controls: \(semitones: 0, blend: -1, level: 1, windowSize: 0\.2, /);
  assert.match(
    code,
    /key: \\smoothing, def: \\smoothing, controls: \(enabled: 0, amount: 0\.5, controlLag: 0, mxFirst: 0, mxCount: 256\)/,
  );
  assert.match(code, /\bband1Freq: 1000\b/);
});

test('sorties : commandes par traitement et compresseur et limiteur seulement inseres', () => {
  let s = emptySession();
  const base = outputConvergeCode(s, 'master');
  assert.match(
    base,
    /^~mxOutputApply\.\(\\master, \[\(op: \\ensure, key: \\infraHpf, def: \\mx_output_infraHpf, controls: \(/,
  );
  assert.match(base, /\beqBand1Freq: 1000\b/);
  assert.match(
    base,
    /\(op: \\keep, keys: \[\\infraHpf, \\sideHpf, \\eq, \\mix, \\clipper\]\)\], \[\\infraHpf, \\sideHpf, \\eq, \\mix, \\clipper\]\)$/,
  );
  s = setOutputStage(s, 'cue', 'compressor', { inserted: true }, true);
  s = setOutputStage(s, 'cue', 'limiter', { inserted: true }, true);
  const cue = outputConvergeCode(s, 'cue');
  assert.match(
    cue,
    /key: \\compressor, def: \\mx_output_compander, controls: \(model: \\Compander, compressorThresholdDb: -20, /,
  );
  assert.match(cue, /key: \\limiter, def: \\mx_output_limiter, controls: \(limiterEnabled: 0, limiterCeilingDb: -1, /);
  assert.doesNotMatch(cue, /compressorFadeSeconds/);
  assert.equal(outputLaneCode(s, s), '');
  const mix = outputLaneCode(setOutputStage(s, 'cue', 'mix', { volume: 0.5 }, true), s);
  assert.equal(
    mix,
    '~mxOutputApply.(\\cue, [(op: \\set, key: \\mix, controls: (mixVolume: 0.5))], ' +
      '[\\infraHpf, \\sideHpf, \\eq, \\mix, \\clipper, \\compressor, \\limiter])',
  );
});

test('remove et reset moog', () => {
  assert.equal(removeSourceCode('src-2'), '~mxRemoveSource.("src-2")');
  assert.equal(resetMoogCode('src-2'), '~mxResetMoog.("src-2")');
});

test('addSourceCode imbrique le traitement complet sans le nom', () => {
  const code = addSourceCode(source('src-1', 'Secret'), 4);
  assert.match(code, /^~mxAddSource\.\("src-1", 4, \[1, 2\], 2, \(mix: \(/);
  // La présence de chaque étage facultatif accompagne ses contrôles : une source neuve n'en a aucun.
  assert.match(code, /bandCompressor: \(inserted: 0, low: \(lowThresholdDb: -20/);
  assert.match(code, /eq: \(inserted: 0, bypass: 0, /);
  assert.match(code, /hp: \(inserted: 0, enabled: 0, /);
  assert.match(code, /crossover: \(crossoverLowMidFreq: 250, crossoverMidHighFreq: 4000, /);
  assert.doesNotMatch(code, /ratio|makeupDb|ceilingDb/);
  assert.ok(!code.includes('Secret'));
  const mixed = {
    ...source('src-1', 'A'),
    width: 4,
    inputs: [
      { first: 8, width: 1 },
      { first: 3, width: 2 },
      { first: 5, width: 1 },
    ],
  };
  assert.match(addSourceCode(mixed, 4), /, \[0, -1, 1, 0\]\)$/);
  assert.match(replaceSourceCode(mixed, 4), /, \[0, -1, 1, 0\]\)$/);
  assert.throws(() => addSourceCode(source('src-1', 'x'), 1.5));
});

test('applySessionCode : sources puis paires de sortie, sans noms', () => {
  const session = {
    version: 3,
    nextSourceSeq: 3,
    sources: [source('src-1', 'Alpha'), source('src-2', 'Beta')],
    outputs: { master: defaultOutput(), cue: defaultOutput() },
    outputChannels: { master: 1, cue: 3 },
  };
  const code = applySessionCode(
    session,
    new Map([
      ['src-1', 0],
      ['src-2', 1],
    ]),
  );
  assert.equal(code.match(/~mxAddSource\./g).length, 2);
  assert.equal(code.match(/~mxSetOutputChannels\./g).length, 2);
  assert.ok(code.indexOf('"src-1"') < code.indexOf('"src-2"'));
  assert.ok(!/Alpha|Beta/.test(code));
  assert.throws(() => applySessionCode(session, new Map([['src-1', 0]])));
});

test('replaceSourceCode : un seul appel ~mxReplaceSource avec le traitement complet', () => {
  const code = replaceSourceCode(source('src-1', 'Secret'), 4);
  assert.match(code, /^~mxReplaceSource\.\("src-1", 4, \[1, 2\], 2, \(mix: \(/);
  assert.ok(!code.includes('Secret'));
  const mixed = {
    ...source('src-1', 'A'),
    width: 4,
    inputs: [
      { first: 8, width: 1 },
      { first: 3, width: 2 },
      { first: 5, width: 1 },
    ],
  };
  assert.match(addSourceCode(mixed, 4), /, \[0, -1, 1, 0\]\)$/);
  assert.match(replaceSourceCode(mixed, 4), /, \[0, -1, 1, 0\]\)$/);
  assert.throws(() => replaceSourceCode(source('src-1', 'x'), -1));
});

test('ensureWidthCode : largeur entière de 1 à 256 uniquement', () => {
  assert.equal(ensureWidthCode(4), '~mxEnsureWidth.(4)');
  assert.throws(() => ensureWidthCode(0));
  assert.throws(() => ensureWidthCode(257));
  assert.throws(() => ensureWidthCode(1.5));
});

test('couloir vide : la source neuve ne garde que lecture, gain et mix ; insérer crée, retirer libère', () => {
  const { session: s } = addSourceTo(emptySession(), { name: 'A', firstChannel: 1, width: 2 });
  const created = sourceLaneCode(s, emptySession());
  assert.match(created, /\(op: \\keep, keys: \[\\input, \\inputGain, \\mix\]\)\], \[\\input, \\inputGain, \\mix\]\)$/);
  const withEq = setSourcePresence(s, 'src-1', 'eq', true);
  const inserted = sourceLaneCode(withEq, s);
  assert.match(
    inserted,
    /^~mxSourceApply\.\("src-1", \[\(op: \\create, key: \\eq, def: \\eqdirect, controls: \(bypass: 0, /,
  );
  assert.match(inserted, /after: \\inputGain\)\], \[\\input, \\inputGain, \\eq, \\mix\]\)$/);
  assert.doesNotMatch(inserted, /inserted/);
  assert.equal(
    sourceLaneCode(s, withEq),
    '~mxSourceApply.("src-1", [(op: \\free, key: \\eq)], [\\input, \\inputGain, \\mix])',
  );
});

test('sourceLaneCode : opérations minimales pour une source en place, mise en conformité sinon', () => {
  const s = fullSource();
  assert.equal(sourceLaneCode(s, s), '');
  const changed = setSourceStage(s, 'src-1', 'pitch', { blend: 0.25 }, true);
  assert.equal(
    sourceLaneCode(changed, s),
    '~mxSourceApply.("src-1", [(op: \\set, key: \\pitch, controls: (blend: 0.25))], ' +
      '[\\input, \\smoothing, \\inputCompressor, \\inputGain, \\eq, \\pitch, \\dyn, \\mix])',
  );
  const created = sourceLaneCode(s, emptySession());
  assert.match(created, /^~mxSourceApply\.\("src-1", \[\(op: \\ensure, key: \\input, def: \\in, /);
  assert.match(created, /\(op: \\keep, keys: \[\\input, \\smoothing, /);
  assert.equal(sourceLaneCode(s, s, true), created, 'preset : sources reconstruites, mise en conformité');
});

test('laneSpectrumCode : propriétaire SuperCollider de chaque sorte de couloir, couloirs absents écartés', () => {
  const session = {
    lanes: [
      { id: 'l-src', kind: 'source', sourceId: 'src-1' },
      { id: 'l-bus', kind: 'bus', width: 4 },
      { id: 'l-band', kind: 'band', splitterId: 'split-1' },
      { id: 'l-out', kind: 'output', outputId: 'cue' },
    ],
  };
  const code = laneSpectrumCode(session, new Set(['l-src', 'l-bus', 'l-band', 'l-out', 'absent']));
  assert.ok(code.startsWith('~mxLaneSpectrumSet.([["l-src","source","src-1",nil],["l-bus","bus","l-bus",nil],'));
  assert.ok(code.includes('["l-band","band","l-band",nil],["l-out","output","cue",nil]],['));
  assert.ok(!code.includes('absent'));
  assert.ok(code.endsWith(`[${ANALYZER_BANDS_HZ.join(',')}],15)`));
  assert.equal(laneSpectrumCode(session, new Set()), `~mxLaneSpectrumSet.([],[${ANALYZER_BANDS_HZ.join(',')}],15)`);
  // Points après une étape : nœud fixe (symbole), étape de programme dans une bande (cherchée dans la racine).
  const withSteps = {
    lanes: [
      {
        id: 'l-src',
        kind: 'source',
        sourceId: 'src-1',
        steps: [
          { id: 's-in', type: 'processing', stage: 'input' },
          { id: 's-dyn', type: 'processing', stage: 'bandCompressor' },
          { id: 'split-1', type: 'splitter', bands: [{ laneId: 'l-band' }] },
          { id: 's-sum', type: 'sum', splitterId: 'split-1' },
        ],
      },
      { id: 'l-band', kind: 'band', splitterId: 'split-1', steps: [{ id: 'c-1', type: 'processing', custom: true }] },
    ],
  };
  const points = laneSpectrumCode(withSteps, new Set(['l-src@s-in', 'l-src@s-dyn', 'l-band@c-1', 'l-src@inconnue']));
  assert.ok(points.includes('["l-src@s-in","source","src-1",\\inputGain]'));
  assert.ok(points.includes('["l-src@s-dyn","source","src-1",\\dyn]'));
  assert.ok(points.includes('["l-band@c-1","source","src-1","c-1"]'));
  assert.ok(!points.includes('inconnue'));
  assert.throws(() => laneSpectrumCode(session, new Set(), [100]), /31 fréquences/);
  assert.throws(() => laneSpectrumCode(session, new Set(), ANALYZER_BANDS_HZ, 0), /Cadence/);
});
