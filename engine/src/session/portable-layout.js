import { z } from 'zod';
import { ApiError, codes } from '../contract/errors.js';

const labels = [
  'gain',
  'air',
  'presence',
  'body',
  'bass',
  'frequency',
  'resonance',
  'filter',
  'level',
  'mute',
  'cue',
  'high',
  'mid',
  'low',
];
const name = (max) =>
  z
    .string()
    .min(1)
    .max(max)
    .regex(/^[^\p{C}\u2028\u2029]+$/u);
const knobs = ['classic', 'drag', 'stepper', 'arc'];
const faders = ['classic', 'wide', 'bars'];
const bands = ['low', 'mid', 'high'];
// Every DSP family lists the parameters a brick can show. Hidden parameters stay at the model value.
export const PORTABLE_DSP = {
  input: ['gain'],
  eq: ['enabled', 'air', 'presence', 'body', 'bass'],
  vcf: ['enabled', 'frequency', 'resonance'],
  multiband: [
    'enabled',
    ...bands.flatMap((band) =>
      ['bypass', 'thresholdDb', 'slopeBelow', 'slopeAbove', 'attackMs', 'releaseMs'].map((key) => band + '.' + key),
    ),
  ],
  mix: ['level', 'mute', 'cue'],
  output: ['high', 'mid', 'low', 'level', 'mute'],
};
const movable = ['input', 'eq', 'vcf', 'multiband'];
const dspNames = {
  input: 'Gain d’entrée',
  eq: 'DJ EQ 4',
  vcf: 'DJ VCF',
  multiband: 'Compresseur multibande',
  mix: 'Volume, muet et Cue',
  output: 'Égaliseur et volume de sortie',
};
const paramNames = {
  enabled: 'Activé',
  gain: 'Gain',
  air: 'Air',
  presence: 'Présence',
  body: 'Corps',
  bass: 'Grave',
  frequency: 'Fréquence',
  resonance: 'Résonance',
  level: 'Volume',
  mute: 'Muet',
  cue: 'Cue',
  high: 'Aigu',
  mid: 'Médium',
  low: 'Grave',
  bypass: 'Contourner',
  thresholdDb: 'Seuil',
  slopeBelow: 'Pente sous le seuil',
  slopeAbove: 'Pente au-dessus du seuil',
  attackMs: 'Attaque',
  releaseMs: 'Relâchement',
};
const bandNames = { low: 'Grave', mid: 'Médium', high: 'Aigu' };
const switches = new Set(['enabled', 'mute', 'cue', 'bypass']);
const paramBrick = (key) => (switches.has(key.split('.').at(-1)) ? 'switch' : key === 'level' ? 'fader' : 'knob');

// The desktop builds the brick editor from this catalog, so the API stays the only source of the DSP list.
export function portableCatalog(profile) {
  const present = new Set(['input', 'mix', 'output']);
  for (const chain of profile?.program ?? [[[0], [1]]])
    for (const [kind] of chain) present.add(['eq', 'vcf', 'multiband'][kind]);
  return Object.entries(PORTABLE_DSP)
    .filter(([dsp]) => present.has(dsp))
    .map(([dsp, params]) => ({
      id: dsp,
      name: dspNames[dsp],
      movable: movable.includes(dsp),
      params: params.map((key) => {
        const [band, field] = key.includes('.') ? key.split('.') : [null, key];
        return {
          key: dsp + '.' + key,
          name: band ? bandNames[band] + ' · ' + paramNames[field] : paramNames[field],
          brick: paramBrick(key),
        };
      }),
    }));
}
const constantKeys = Object.entries(PORTABLE_DSP).flatMap(([dsp, params]) => params.map((key) => dsp + '.' + key));
const brickSchema = z.strictObject({
  knob: z.enum(knobs).optional(),
  fader: z.enum(faders).optional(),
  probe: z.enum(['spectrogram', 'spectrum']).optional(),
  tabs: z
    .array(name(24).refine((s) => s.trim() === s))
    .max(6)
    .optional(),
  dsp: z
    .partialRecord(
      z.enum(Object.keys(PORTABLE_DSP)),
      z.strictObject({
        tab: z.int().min(0).max(6).optional(),
        knob: z.enum(knobs).optional(),
        fader: z.enum(faders).optional(),
      }),
    )
    .optional(),
  constants: z.array(z.enum(constantKeys)).max(constantKeys.length).optional(),
});
const layoutSchema = z.strictObject({
  interface: brickSchema.optional(),
  labels: z
    .partialRecord(
      z.enum(labels),
      name(12).refine((s) => s.trim() === s),
    )
    .optional(),
  columnLabels: z.record(z.string().regex(/^(0|[1-9]\d{0,2})$/), name(32)).optional(),
  columnOrder: z.array(z.int().min(0).max(127)).max(128).optional(),
});
// Layouts saved before the brick interface keep their labels, order and column names.
export function currentLayout(layout = {}) {
  return Object.fromEntries(Object.entries(layout).filter(([key]) => Object.hasOwn(layoutSchema.shape, key)));
}
const rev = z.string().regex(/^[a-f0-9]{64}$/);
export const LayoutRevision = z.strictObject({ revision: rev, layoutRevision: z.union([z.literal(''), rev]) });
export const LayoutSave = LayoutRevision.extend({ layout: layoutSchema, icon: z.base64().max(54616) });
export const LayoutExport = LayoutRevision.extend({
  scmixerVersion: z
    .string()
    .regex(/^\d{1,5}(\.\d{1,5}){2,3}$/)
    .optional(),
});

export const ExecutableBuild = z.object({
  model: LayoutRevision.extend({ id: z.string().regex(/^preset-[1-9]\d*$/) }),
  version: z.string().regex(/^\d+\.\d+\.\d+-build\.\d+(-r\d+)?$/),
  executable: z
    .string()
    .max(200)
    .regex(/^[A-Za-z0-9][A-Za-z0-9 .-]*\.exe$/),
  run: z.string().regex(/^\d+$/),
});

const fail = (message) => {
  throw new ApiError('VALIDATION', codes.VALIDATION, message);
};

export function validatePortableLayout(profile, { layout, icon }) {
  const inputs = profile.first.length - 2;
  const order = layout.columnOrder;
  if (order && (order.length !== inputs || new Set(order).size !== inputs || order.some((i) => i >= inputs)))
    fail('La maquette doit contenir un ordre unique pour toutes les tranches.');
  if (Object.keys(layout.columnLabels ?? {}).some((key) => Number(key) >= inputs))
    fail('Un libellé de tranche ne correspond à aucune entrée.');
  const bricks = layout.interface ?? {};
  const tabs = bricks.tabs ?? [];
  if (new Set(tabs).size !== tabs.length) fail('Deux onglets portent le même nom.');
  const kinds = new Set(['input', 'mix', 'output']);
  for (const chain of profile.program ?? [[[0], [1]]])
    for (const [kind] of chain) kinds.add(['eq', 'vcf', 'multiband'][kind]);
  for (const [dsp, style] of Object.entries(bricks.dsp ?? {})) {
    if (!kinds.has(dsp)) fail('Traitement absent du modèle : ' + dsp + '.');
    if (style.tab > tabs.length) fail('Onglet inexistant pour ' + dsp + '.');
    if (style.tab && !movable.includes(dsp)) fail('Le traitement ' + dsp + ' reste dans l’onglet Mixeur.');
  }
  for (const key of bricks.constants ?? [])
    if (!kinds.has(key.split('.')[0])) fail('Constante d’un traitement absent du modèle : ' + key + '.');
  if (new Set(bricks.constants).size !== (bricks.constants ?? []).length) fail('Constante répétée.');
  if (!icon) return;
  const bytes = Buffer.from(icon, 'base64');
  if (bytes.length < 6 || bytes.length > 40 * 1024 || bytes.readUInt16LE(0) || bytes.readUInt16LE(2) !== 1)
    fail('Icône ICO invalide (40 Kio maximum).');
  const count = bytes.readUInt16LE(4);
  const end = 6 + 16 * count;
  if (!count || end > bytes.length) fail('Table des images ICO invalide.');
  for (let i = 0; i < count; i++) {
    const size = bytes.readUInt32LE(6 + 16 * i + 8);
    const offset = bytes.readUInt32LE(6 + 16 * i + 12);
    if (!size || offset < end || offset + size > bytes.length) fail('Image ICO tronquée.');
  }
}
