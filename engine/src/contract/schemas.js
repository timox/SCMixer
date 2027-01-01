import { MAX_CHANNELS } from './channel-limits.js';
import { VariantControls, VariantValues, validValues, clashesWithStage, HostGainMax } from './variant-controls.js';
import { z } from 'zod';
import { lanesSchema, LaneClip, LaneTone, LaneFile, LaneRecord, LANE_FILE_EXTENSIONS } from './lanes.js';
import { outputSynthDefModelIds, synthDefModelIds, SYNTHDEF_CATALOG } from './synthdef-catalog.js';
import { NativeFaustModulations } from './faust-dsp.js';
import { VARIANT_ID, variantDefName } from './variant-identity.js';

export { MAX_CHANNELS };
/** Maximum de la plage d'attaque (ms) : borne unique du contrat, dont dérive le délai maximal de CompanderD. */
export const ATTACK_MS_MAX = 100;
/**
 * Maximum de windowSize de PitchShift (s) : borne unique du contrat. PitchShift alloue son tampon à la
 * création du Synth (PitchShift.schelp : windowSize « cannot be modulated ») : memSize est dimensionné
 * pour ce maximum (server-options.js) et sc/source-defs.scd borne windowSize à la même valeur.
 */
export const PITCH_WINDOW_MAX_SECONDS = 0.2;
/** Maximum de la durée d'anticipation du Limiter (ms) : même principe (Limiter.schelp : dur « cannot be modulated »). */
export const LIMITER_DUR_MAX_MS = 50;
export const SOURCE_STAGES = ['mix', 'input', 'inputCompressor', 'eq', 'hp', 'lp', 'pitch', 'smoothing'];
export const OUTPUT_STAGES = ['mix', 'eq', 'infraHpf', 'sideHpf', 'clipper', 'compressor', 'limiter'];
export const BANDS = ['low', 'mid', 'high'];
/** Objets adressables sous bandCompressor : les trois bandes et les filtres de répartition. */
export const BAND_GROUPS = [...BANDS, 'crossover'];
/** Filtres LR4 de la répartition : chaque cascade est formée de deux UGens identiques (LPF/HPF) en série. */
export const CROSSOVER_CASCADES = ['lowLp', 'midHp', 'midLp', 'highHp'];

const range = (min, max) => z.number().min(min).max(max);
const unit = () => range(0, 1);
const name = () => z.string().min(1).max(60);
const hz = () => range(20, 20000);
const controlLag = () => range(0, 2);
const mul = (max = 4) => range(0, max);
const add = () => range(-1, 1);
const level = () => range(0, 2);
const slope = () => range(0.05, 10);

export const CompBand = z.strictObject({
  thresholdDb: range(-80, 0),
  slopeBelow: slope(),
  slopeAbove: slope(),
  attackMs: range(1, ATTACK_MS_MAX),
  releaseMs: range(10, 1000),
  mul: mul(16),
  add: add(),
  bypass: z.boolean(),
  controlLag: controlLag(),
});

/** Points de l'égaliseur (une bande par point). Huit au plus : nombre fixé par SCMixer, pas par SuperCollider. */
export const EQ_EXTRA_BANDS = ['band1', 'band2', 'band3', 'band4', 'band5', 'band6', 'band7', 'band8'];
/** Formes exclusives d'un point ; toutes éteintes, le point est une cloche. */
export const EQ_POINT_SHAPES = ['Notch', 'BandPass', 'HighPass', 'LowPass', 'LowShelf', 'HighShelf'];
const eqBandShape = {
  Name: z.string().trim().default(''),
  Enabled: z.boolean().default(false),
  Notch: z.boolean().default(false),
  BandPass: z.boolean().default(false),
  HighPass: z.boolean().default(false),
  LowPass: z.boolean().default(false),
  LowShelf: z.boolean().default(false),
  HighShelf: z.boolean().default(false),
  Steep: z.boolean().default(false),
  Freq: hz().default(1000),
  Bandwidth: range(0.05, 2).default(0.5),
  Q: range(0.1, 10).default(0.71),
  Gain: range(-24, 24).default(0),
};
const eqExtraShape = Object.fromEntries(
  EQ_EXTRA_BANDS.flatMap((band) => Object.entries(eqBandShape).map(([field, schema]) => [band + field, schema])),
);
const eqShape = () => ({
  bypass: z.boolean().default(false),
  low: unit(),
  mid: unit(),
  high: unit(),
  rangeDb: range(0, 24),
  lowMute: z.boolean().default(false),
  midMute: z.boolean().default(false),
  highMute: z.boolean().default(false),
  lowSolo: z.boolean().default(false),
  midSolo: z.boolean().default(false),
  highSolo: z.boolean().default(false),
  lowMidFreq: hz().default(250),
  midHighFreq: hz().default(4000),
  lowFreq: hz(),
  lowRs: range(0.1, 10),
  lowMul: mul(),
  lowAdd: add(),
  midFreq: hz(),
  midRq: range(0.05, 10),
  midMul: mul(),
  midAdd: add(),
  highFreq: hz(),
  highRs: range(0.1, 10),
  highMul: mul(),
  highAdd: add(),
  controlLag: controlLag(),
  ...eqExtraShape,
});
// `inserted` (étages de source seulement) : présence du nœud dans scsynth. Absent d'une session enregistrée
// avant le couloir vide, il vaut true (nœud existant) ; une source neuve le met à false (couloir vide).
const PRESENCE = { inserted: z.boolean().default(true) };
const eqSchema = (extra = {}) =>
  z
    .strictObject({ ...extra, ...eqShape() })
    .refine((v) => v.lowMidFreq < v.midHighFreq, { message: 'lowMidFreq doit être inférieur à midHighFreq' })
    .superRefine((eq, ctx) => {
      for (const band of EQ_EXTRA_BANDS) {
        const shapes = EQ_POINT_SHAPES.filter((shape) => eq[band + shape]);
        if (shapes.length > 1)
          ctx.addIssue({
            code: 'custom',
            path: [band + shapes[1]],
            message:
              'Choisir une seule forme par bande : cloche, coupe-bande, passe-bande, passe-haut, passe-bas ou plateau.',
          });
      }
    });
const Eq = eqSchema();
const SourceEq = eqSchema(PRESENCE);
const OutputEq = Eq;

const hzOrder = (schema) => schema.refine((v) => v.minHz < v.maxHz, { message: 'minHz doit être inférieur à maxHz' });

const crossoverShape = { lowMidFreq: hz(), midHighFreq: hz(), controlLag: controlLag() };
for (const cascade of CROSSOVER_CASCADES) {
  for (const n of [1, 2]) {
    crossoverShape[`${cascade}${n}Mul`] = mul();
    crossoverShape[`${cascade}${n}Add`] = add();
  }
}
export const Crossover = z
  .strictObject(crossoverShape)
  .refine((v) => v.lowMidFreq < v.midHighFreq, { message: 'lowMidFreq doit être inférieur à midHighFreq' });

const DEFAULT_SMOOTHING = { inserted: false, enabled: false, amount: 0.5, controlLag: 0 };
export const SourceProcessing = z.strictObject({
  mix: z.strictObject({
    volume: unit(),
    cue: unit(),
    mute: z.boolean(),
    balance: unit(),
    useSplay: z.boolean().default(false),
    panLevel: level(),
    balanceLevel: level(),
    spread: unit(),
    splayLevel: level(),
    center: range(-1, 1),
    levelComp: unit(),
    controlLag: controlLag(),
  }),
  input: z.strictObject({
    gain: unit(),
    dcBlock: z.boolean().default(false),
    mul: mul(),
    add: add(),
    controlLag: controlLag(),
  }),
  inputCompressor: CompBand.extend(PRESENCE),
  smoothing: z
    .strictObject({
      ...PRESENCE,
      enabled: z.boolean(),
      amount: unit(),
      controlLag: controlLag(),
    })
    .default(DEFAULT_SMOOTHING),
  eq: SourceEq,
  hp: hzOrder(
    z.strictObject({
      // Missing in saved v3 sessions means “existing filter node”; new sessions set false explicitly below.
      inserted: z.boolean().default(true),
      enabled: z.boolean(),
      model: z.enum(synthDefModelIds('hp')),
      freq: unit(),
      minHz: hz(),
      maxHz: hz(),
      q: range(0.5, 10),
      mul: range(0, 2),
      add: add(),
      floorHz: hz(),
      controlLag: controlLag(),
    }),
  ),
  lp: hzOrder(
    z.strictObject({
      // Preserve the old graph for saved sessions; new sessions set false explicitly below.
      inserted: z.boolean().default(true),
      enabled: z.boolean(),
      model: z.enum(synthDefModelIds('lp')),
      freq: unit(),
      minHz: hz(),
      maxHz: hz(),
      q: range(0.5, 10),
      gain: range(0, 4),
      mul: range(0, 2),
      add: add(),
      controlLag: controlLag(),
    }),
  ),
  pitch: z
    .strictObject({
      ...PRESENCE,
      semitones: z.number().int().min(-12).max(12),
      blend: range(-1, 1),
      level: level(),
      windowSize: range(0.01, PITCH_WINDOW_MAX_SECONDS),
      pitchDispersion: range(0, 1),
      timeDispersion: range(0, PITCH_WINDOW_MAX_SECONDS),
      mul: mul(),
      add: add(),
      controlLag: controlLag(),
    })
    .refine((v) => v.timeDispersion <= v.windowSize, {
      message: 'timeDispersion ne peut pas dépasser windowSize (PitchShift.schelp)',
    }),
  bandCompressor: z.strictObject({
    ...PRESENCE,
    low: CompBand,
    mid: CompBand,
    high: CompBand,
    crossover: Crossover,
  }),
});

const channel = z.number().int().min(1).max(MAX_CHANNELS);
const inputId = z.string().regex(/^src-[1-9]\d*\.in[1-9]\d*$/);
/**
 * Application cliente de TimoxVasio qui alimente une entrée : nom de son exécutable et premier de ses canaux de
 * sortie ASIO. SCMixer crée la route correspondante vers les entrées de scsynth (une par canal de l'entrée).
 */
export const SourceFeed = z.strictObject({
  application: z
    .string()
    .trim()
    .min(1)
    .max(128)
    .regex(/^[^:\\/]+$/, "Nom d'exécutable attendu"),
  channel,
});
const SourceInput = z.strictObject({
  id: inputId.optional(),
  first: channel,
  width: z.union([z.literal(1), z.literal(2)]),
  name: z.string().trim().max(40).optional(),
  feed: SourceFeed.optional(),
});
// Source fichier : un fichier WAV, AIFF ou FLAC lu par SuperCollider remplace les entrées TimoxVasio.
const sourceFilePath = z
  .string()
  .min(1)
  .refine(
    (p) => LANE_FILE_EXTENSIONS.some((ext) => p.toLowerCase().endsWith(ext)),
    'Fichier WAV, AIFF ou FLAC attendu (le MP3 n’est pas pris en charge).',
  );
export const SourceFile = z.strictObject({
  path: sourceFilePath,
  playing: z.boolean(),
  loop: z.boolean(),
  link: z.boolean().optional(),
});
export const SOURCE_FILE_WIDTHS = [1, 2];
export const SourcePatch = z
  .strictObject({
    name: z.string().trim().max(60).optional(),
    inputs: z.array(SourceInput).min(1).max(MAX_CHANNELS).optional(),
    firstChannel: channel.optional(),
    width: channel.optional(),
    file: SourceFile.partial().optional(),
  })
  .refine(
    (value) => !value.inputs || (value.firstChannel === undefined && value.width === undefined),
    'Indiquer les entrées ou une plage contiguë.',
  )
  .refine(
    (value) => !value.file || (!value.inputs && value.firstChannel === undefined),
    'Une source lit soit un fichier, soit des entrées TimoxVasio.',
  );
export const SourceCreate = SourcePatch.refine(
  (value) =>
    !!value.inputs || (value.firstChannel !== undefined && value.width !== undefined) || value.file?.path !== undefined,
  'Indiquer les entrées de la source ou un fichier audio.',
).refine(
  (value) => !value.file || value.width === undefined || SOURCE_FILE_WIDTHS.includes(value.width),
  'Une source fichier est mono ou stéréo.',
);

export const VARIANT_STAGES = Object.freeze({
  source: Object.freeze(Object.keys(SYNTHDEF_CATALOG.source)),
  output: Object.freeze(Object.keys(SYNTHDEF_CATALOG.output)),
});
export const VariantName = z.string().trim().min(1).max(60);
export const VariantNote = z.string().max(4000);
export const MAX_VARIANT_FORMULA_LENGTH = 4096;
export const VariantFormula = z
  .string()
  .max(MAX_VARIANT_FORMULA_LENGTH)
  .refine((text) => text.trim().length > 0, 'expression attendue');

export const ProcessingVariantSnapshot = z
  .strictObject({
    id: z.string().regex(VARIANT_ID),
    originEffectId: z.string().regex(VARIANT_ID).optional(),
    published: z.boolean().optional(),
    scope: z.enum(['source', 'output']),
    stage: z.string(),
    model: z.string(),
    name: VariantName,
    note: VariantNote,
    native: z.literal(false),
    settings: z.record(z.string(), z.union([z.number(), z.string(), z.boolean()])),
    formula: VariantFormula,
    controls: VariantControls.optional(),
    values: VariantValues.optional(),
    def: z.string(),
  })
  .superRefine((entry, ctx) => {
    if (!VARIANT_STAGES[entry.scope].includes(entry.stage)) {
      ctx.addIssue({ code: 'custom', path: ['stage'], message: 'étage inconnu' });
      return;
    }
    const { models } = SYNTHDEF_CATALOG[entry.scope][entry.stage];
    if (
      clashesWithStage(entry.controls, variantSettingsSchema(entry.scope, entry.stage).shape) ||
      !variantSettingsSchema(entry.scope, entry.stage).safeParse(entry.settings).success ||
      !models.some(({ id }) => id === entry.model) ||
      (entry.settings.model ?? models[0].id) !== entry.model
    ) {
      ctx.addIssue({ code: 'custom', path: ['settings'], message: 'réglages incompatibles avec l’étage ou le modèle' });
    }
    if (!validValues(entry.controls, entry.values))
      ctx.addIssue({ code: 'custom', path: ['values'], message: 'Variable inconnue ou hors plage.' });
    if (entry.def !== variantDefName(entry.id, entry.scope, entry.formula, entry.controls)) {
      ctx.addIssue({
        code: 'custom',
        path: ['def'],
        message: 'nom de SynthDef incohérent avec l’identifiant ou la formule',
      });
    }
  });

export const Lanes = lanesSchema(ProcessingVariantSnapshot);

function variantSelection(scope) {
  return z
    .partialRecord(z.enum(VARIANT_STAGES[scope]), ProcessingVariantSnapshot)
    .superRefine((variants, ctx) => {
      for (const [stage, entry] of Object.entries(variants)) {
        if (entry.scope !== scope || entry.stage !== stage) {
          ctx.addIssue({ code: 'custom', path: [stage], message: 'variante incompatible avec l’étage' });
        }
      }
    })
    .optional();
}

const SourceFields = z.strictObject({
  id: z.string().min(1),
  name: name().optional(),
  inputs: z.array(SourceInput.extend({ id: inputId })),
  nextInputSeq: z.number().int().positive(),
  firstChannel: channel.optional(),
  width: channel,
  file: SourceFile.optional(),
  processing: SourceProcessing,
  variants: variantSelection('source'),
});
const sourceKind = (source) =>
  source.file
    ? source.inputs.length === 0 && source.firstChannel === undefined && SOURCE_FILE_WIDTHS.includes(source.width)
    : source.inputs.length >= 1 && source.firstChannel !== undefined;
const SOURCE_KIND_MESSAGE = 'Une source lit soit un fichier (sans entrée), soit au moins une entrée TimoxVasio.';
export const Source = SourceFields.refine(sourceKind, SOURCE_KIND_MESSAGE);

export const Output = z.strictObject({
  mix: z.strictObject({ volume: unit(), controlLag: controlLag() }),
  eq: OutputEq,
  infraHpf: z.strictObject({
    enabled: z.boolean(),
    hz: range(20, 200),
    mul: mul(),
    add: add(),
    controlLag: controlLag(),
  }),
  sideHpf: z.strictObject({
    enabled: z.boolean(),
    hz: range(20, 1000),
    mul: mul(),
    add: add(),
    controlLag: controlLag(),
  }),
  clipper: z
    .strictObject({ enabled: z.boolean(), lo: range(-4, 4), hi: range(-4, 4), controlLag: controlLag() })
    .refine((v) => v.lo < v.hi, { message: 'lo doit être inférieur à hi (Clip.schelp)' }),
  compressor: z.strictObject({
    inserted: z.boolean().default(true),
    model: z.enum(outputSynthDefModelIds('compressor')),
    thresholdDb: range(-80, 0),
    slopeBelow: slope(),
    slopeAbove: slope(),
    attackMs: range(1, ATTACK_MS_MAX),
    releaseMs: range(10, 1000),
    mul: mul(16),
    add: add(),
    bypass: z.boolean(),
    controlLag: controlLag(),
  }),
  limiter: z.strictObject({
    inserted: z.boolean().default(true),
    enabled: z.boolean(),
    ceilingDb: range(-24, 0),
    durMs: range(1, LIMITER_DUR_MAX_MS),
    controlLag: controlLag(),
  }),
});
export const OutputSnapshot = Output.extend({ variants: variantSelection('output') });

export function variantSettingsSchema(scope, stage) {
  if (scope === 'source' && stage === 'laneTone') return LaneTone;
  if (scope === 'source' && stage === 'laneClip') return LaneClip;
  if (scope === 'source' && stage === 'laneFile') return LaneFile;
  if (scope === 'source' && stage === 'laneRecord') return LaneRecord;
  return (scope === 'output' ? Output : SourceProcessing).shape[stage];
}

export const OutputChannels = z.strictObject({
  master: z.union([z.literal(1), z.literal(3), z.literal(5), z.literal(7)]),
  cue: z.union([z.literal(1), z.literal(3), z.literal(5), z.literal(7)]),
});

/**
 * Paire physique choisie pour Master et Cue : identifiant TimoxVasio du canal gauche (physical:<pilote>:output:<n>,
 * n impair), ou null tant qu'aucune n'est choisie. SCMixer en tire ses routes dans TimoxVasio.
 */
const PhysicalOutput = z
  .string()
  .regex(/^physical:.+:output:\d*[13579]$/, 'Paire physique attendue : physical:<pilote>:output:<canal impair>')
  .nullable();
export const OutputDestinations = z.strictObject({ master: PhysicalOutput, cue: PhysicalOutput });

/** Source enregistrée : identité et entrées ; ses traitements sont dans son couloir. */
export const SourceIdentity = SourceFields.omit({ processing: true, variants: true }).refine(
  sourceKind,
  SOURCE_KIND_MESSAGE,
);

/**
 * Session enregistrée (version 5) : les couloirs portent tous les traitements ; chaque bande est un couloir. Les vues `processing`,
 * `variants` et `outputs` exposées par l'API sont dérivées des couloirs (session/session-lanes.js).
 */
export const Session = z.strictObject({
  version: z.literal(5),
  nextSourceSeq: z.number().int().min(1),
  sources: z.array(SourceIdentity),
  outputChannels: OutputChannels.default({ master: 1, cue: 3 }),
  outputDestinations: OutputDestinations.default({ master: null, cue: null }),
  lanes: Lanes,
});

export const ModelProbes = z
  .array(
    z.strictObject({
      point: z.string().regex(/^[\w.-]+@[\w.-]+$/),
      mode: z.enum(['spectrum', 'history', 'meter']),
      channels: z
        .union([
          z.literal('all'),
          z.strictObject({
            first: z.number().int().min(1).max(MAX_CHANNELS),
            width: z.union([z.literal(1), z.literal(2)]),
          }),
        ])
        .optional(),
      fields: z.array(z.string().min(1)).optional(),
    }),
  )
  .refine((rows) => new Set(rows.map((r) => r.point)).size === rows.length, 'Sonde en double.');
export const HostEffectSelection = z.union([
  z.string().min(1),
  z
    .strictObject({
      id: z.string().min(1),
      profile: z.string().min(1).optional(),
      parallel: z.literal(true).optional(),
      modulation: NativeFaustModulations.optional(),
      gainMax: HostGainMax.optional(),
      values: z.record(z.string(), z.number()).optional(),
    })
    .refine(
      ({ profile, parallel, modulation, gainMax, values }) =>
        profile !== undefined ||
        parallel !== undefined ||
        modulation !== undefined ||
        gainMax !== undefined ||
        values !== undefined,
      'Préciser le profil, le mode parallèle, la modulation, le gain maximal ou les valeurs.',
    ),
]);
export const PresetCreate = z.union([
  z.strictObject({
    name: name(),
    template: z.literal('vst3Circuit'),
    draft: z.literal(true).optional(),
  }),
  z.strictObject({
    name: name(),
    template: z.literal('circuitCopy'),
    draft: z.literal(true).optional(),
    presetId: z.string().min(1),
  }),
  z.strictObject({
    name: name(),
    template: z.literal('standaloneCircuit'),
    draft: z.literal(true).optional(),
    sourceId: z.string().min(1),
    outputPorts: z
      .array(
        z.strictObject({
          firstChannel: z.number().int().min(1).max(MAX_CHANNELS),
          width: z.number().int().min(1).max(MAX_CHANNELS),
        }),
      )
      .min(1),
  }),
  z.strictObject({ name: name(), template: z.literal('session'), probes: ModelProbes.optional() }),
  z.strictObject({ name: name(), template: z.literal('fourStereo').optional() }),
  z.strictObject({ name: name(), template: z.literal('pairStrips'), sourceId: z.string().min(1) }),
  z.strictObject({
    name: name(),
    template: z.enum(['vst3', 'standaloneEffects']),
    width: z.union([z.literal(1), z.literal(2)]),
    effects: z.array(HostEffectSelection).min(1).max(256),
  }),
]);

/** Bancs de mesure : méthodes du banc EQ (bruit rose à la place de Master) et durée du banc compresseur. */
export const EQ_BENCH_METHODS = ['legacyStack', 'threeBand'];
export const COMPRESSOR_BENCH_SECONDS = 3;
/** Réglages initiaux du banc EQ (méthode à trois bandes, bandes neutres). */
export function defaultEqBench() {
  return { method: 'threeBand', parameters: { low: 0.5, mid: 0.5, high: 0.5 } };
}

/** Corps de POST /api/recording/start : précision du fichier WAV. */
export const RecordingStart = z.strictObject({ sampleFormat: z.enum(['int16', 'int24', 'float']) });

export const EqBench = z.strictObject({
  method: z.enum(EQ_BENCH_METHODS),
  parameters: z.strictObject({ low: unit(), mid: unit(), high: unit() }),
});

function defaultCompBand() {
  return {
    thresholdDb: -20,
    slopeBelow: 1,
    slopeAbove: 0.25,
    attackMs: 10,
    releaseMs: 100,
    mul: 1,
    add: 0,
    bypass: true,
    controlLag: 0,
  };
}

function defaultEq(lowFreq) {
  return {
    bypass: false,
    low: 0.5,
    mid: 0.5,
    high: 0.5,
    rangeDb: 12,
    lowMute: false,
    midMute: false,
    highMute: false,
    lowSolo: false,
    midSolo: false,
    highSolo: false,
    lowMidFreq: 250,
    midHighFreq: 4000,
    lowFreq,
    lowRs: 0.5,
    lowMul: 1,
    lowAdd: 0,
    midFreq: 1000,
    midRq: 0.7,
    midMul: 1,
    midAdd: 0,
    highFreq: 8000,
    highRs: 0.5,
    highMul: 1,
    highAdd: 0,
    controlLag: 0,
    ...Object.fromEntries(Object.entries(eqExtraShape).map(([key, schema]) => [key, schema.parse(undefined)])),
  };
}

function defaultCrossover() {
  const crossover = { lowMidFreq: 250, midHighFreq: 4000, controlLag: 0 };
  for (const cascade of CROSSOVER_CASCADES) {
    for (const n of [1, 2]) {
      crossover[`${cascade}${n}Mul`] = 1;
      crossover[`${cascade}${n}Add`] = 0;
    }
  }
  return crossover;
}

export function defaultSourceProcessing() {
  return {
    mix: {
      volume: 1,
      cue: 0,
      mute: false,
      balance: 0.5,
      useSplay: false,
      panLevel: 1,
      balanceLevel: 1,
      spread: 1,
      splayLevel: 1,
      center: 0,
      levelComp: 0.5,
      controlLag: 0,
    },
    input: { gain: 1, dcBlock: false, mul: 1, add: 0, controlLag: 0 },
    // Couloir vide : aucun étage entre l'entrée et le mix n'est présent dans scsynth à la création.
    inputCompressor: { inserted: false, ...defaultCompBand() },
    smoothing: { ...DEFAULT_SMOOTHING },
    eq: { inserted: false, ...defaultEq(80) },
    hp: {
      inserted: false,
      enabled: false,
      model: 'BHiPass',
      freq: 0,
      minHz: 20,
      maxHz: 20000,
      q: 1,
      mul: 1,
      add: 0,
      floorHz: 40,
      controlLag: 0,
    },
    lp: {
      inserted: false,
      enabled: false,
      model: 'BLowPass',
      freq: 1,
      minHz: 20,
      maxHz: 20000,
      q: 1,
      gain: 2,
      mul: 1,
      add: 0,
      controlLag: 0,
    },
    pitch: {
      inserted: false,
      semitones: 0,
      blend: -1,
      level: 1,
      windowSize: PITCH_WINDOW_MAX_SECONDS,
      pitchDispersion: 0,
      timeDispersion: 0.01,
      mul: 1,
      add: 0,
      controlLag: 0,
    },
    bandCompressor: {
      inserted: false,
      low: defaultCompBand(),
      mid: defaultCompBand(),
      high: defaultCompBand(),
      crossover: defaultCrossover(),
    },
  };
}

export function defaultOutput() {
  return {
    mix: { volume: 1, controlLag: 0 },
    eq: defaultEq(200),
    infraHpf: { enabled: false, hz: 25, mul: 1, add: 0, controlLag: 0 },
    sideHpf: { enabled: false, hz: 100, mul: 1, add: 0, controlLag: 0 },
    clipper: { enabled: false, lo: -1, hi: 1, controlLag: 0 },
    compressor: {
      inserted: false,
      model: 'Compander',
      thresholdDb: -20,
      slopeBelow: 1,
      slopeAbove: 0.25,
      attackMs: 10,
      releaseMs: 100,
      mul: 1,
      add: 0,
      bypass: true,
      controlLag: 0,
    },
    limiter: { inserted: false, enabled: false, ceilingDb: -1, durMs: 10, controlLag: 0 },
  };
}
