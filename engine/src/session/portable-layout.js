import { z } from 'zod';
import { ApiError, codes } from '../contract/errors.js';

const name = (max) =>
  z
    .string()
    .min(1)
    .max(max)
    .regex(/^[^\p{C}\u2028\u2029]+$/u);
const knobs = ['classic', 'drag', 'stepper', 'arc', 'dots', 'needle'];
const faders = ['classic', 'wide', 'bars', 'slim', 'led'];
const color = z.string().regex(/^#[0-9a-f]{6}$/);
// Clé d'une famille de traitements du graphe portable (graphCatalog) ou d'un de ses réglages.
const familyKey = z
  .string()
  .regex(/^[A-Za-z][A-Za-z0-9]*(\.[A-Za-z0-9]+){0,2}$/)
  .max(96);
const brickSchema = z.strictObject({
  knob: z.enum(knobs).optional(),
  fader: z.enum(faders).optional(),
  probe: z.enum(['spectrogram', 'spectrum']).optional(),
  tabs: z
    .array(name(24).refine((s) => s.trim() === s))
    .max(6)
    .optional(),
  dsp: z
    .record(
      familyKey,
      z.strictObject({
        tab: z.int().min(0).max(6).optional(),
        knob: z.enum(knobs).optional(),
        fader: z.enum(faders).optional(),
        // Titre du panneau et couleur d'accent du traitement dans le portable.
        label: name(40).optional(),
        color: color.optional(),
      }),
    )
    .optional(),
  constants: z.array(familyKey).max(512).optional(),
  // Libellés des réglages affichés, par clé du catalogue (famille.réglage).
  labels: z.record(familyKey, name(24)).optional(),
  // Boutons « Fiche » des panneaux ; masqués avec false (la fiche reste dans le menu Fiches DSP de SCMixer).
  sheets: z.boolean().optional(),
});
const layoutSchema = z.strictObject({
  interface: brickSchema.optional(),
  columnLabels: z.record(z.string().regex(/^(0|[1-9]\d{0,2})$/), name(32)).optional(),
  columnOrder: z.array(z.int().min(0).max(127)).max(128).optional(),
});
// Layouts saved before the brick interface keep their labels, order and column names.
export function currentLayout(layout = {}) {
  return Object.fromEntries(Object.entries(layout).filter(([key]) => Object.hasOwn(layoutSchema.shape, key)));
}
// Maquettes enregistrées avec l'ancien catalogue fixe (input, eq, vcf, multiband, mix, output) : chaque famille et
// chaque réglage sont retrouvés dans le catalogue du graphe (graphCatalog) par leur traitement et leur contrôle.
// Une entrée sans équivalent (compresseur multibande remplacé par les branches) est retirée.
const LEGACY = {
  input: { family: (f) => f.id === 'input', params: { gain: 'gain' } },
  eq: {
    family: (f) => / - DJ EQ 4$/.test(f.name),
    params: { enabled: 'active', air: 'airDb', presence: 'presenceDb', body: 'bodyDb', bass: 'bassDb' },
  },
  vcf: {
    family: (f) => / - DJ VCF$/.test(f.name),
    params: { enabled: 'active', frequency: 'centerHz', resonance: 'filterQ' },
  },
  mix: { family: (f) => f.id === 'mix', params: { level: 'volume', mute: 'mute', cue: 'cue' } },
  output: {
    family: (f) => f.id === 'output.mix',
    params: { level: 'mixVolume', mute: 'mute', eq: ['output.eq', 'eqBypass'] },
  },
};
export function migrateLayout(layout, bricks) {
  const style = layout?.interface;
  if (!style) return layout;
  const families = new Map(bricks.map((f) => [f.id, f]));
  const legacy = (id) => {
    const entry = LEGACY[id];
    return entry ? { entry, family: bricks.find(entry.family) } : null;
  };
  const current = new Set(bricks.flatMap((f) => f.params.map((p) => p.key)));
  const param = (key) => {
    if (current.has(key)) return key;
    const [id, ...rest] = key.split('.');
    const found = legacy(id);
    const target = found?.entry.params[rest.join('.')];
    if (!target) return null;
    const [familyId, control] = Array.isArray(target) ? target : [found.family?.id, target];
    const family = families.get(familyId);
    return family?.params.find((p) => p.key === familyId + '.' + control || p.name === control)?.key ?? null;
  };
  const dsp = {};
  for (const [id, brick] of Object.entries(style.dsp ?? {})) {
    const target = families.has(id) ? id : legacy(id)?.family?.id;
    if (target) dsp[target] = brick;
  }
  const constants = [...new Set((style.constants ?? []).map(param).filter(Boolean))];
  return {
    ...layout,
    interface: {
      ...style,
      ...(style.dsp && { dsp }),
      ...(style.constants && { constants }),
    },
  };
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

export const LayoutBuild = LayoutExport.extend({ verifyAudio: z.boolean().optional() });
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

export function validatePortableLayout(graph, bricks, { layout, icon }) {
  const inputs = graph.lanes.filter((lane) => lane.kind === 'source').length;
  const order = layout.columnOrder;
  if (order && (order.length !== inputs || new Set(order).size !== inputs || order.some((i) => i >= inputs)))
    fail('La maquette doit contenir un ordre unique pour toutes les tranches.');
  if (Object.keys(layout.columnLabels ?? {}).some((key) => Number(key) >= inputs))
    fail('Un libellé de tranche ne correspond à aucune entrée.');
  const style = layout.interface ?? {};
  const tabs = style.tabs ?? [];
  if (new Set(tabs).size !== tabs.length) fail('Deux onglets portent le même nom.');
  const families = new Map(bricks.map((family) => [family.id, family]));
  for (const [dsp, brick] of Object.entries(style.dsp ?? {})) {
    const family = families.get(dsp);
    if (!family) fail('Traitement absent du modèle : ' + dsp + '.');
    if (brick.tab > tabs.length) fail('Onglet inexistant pour ' + family.name + '.');
    if (brick.tab && !family.movable) fail('Le traitement ' + family.name + ' reste dans l’onglet Mixeur.');
    // Les branches gardent le nom de leurs bandes et l'égaliseur de sortie sa courbe : pas de titre de panneau.
    if (brick.label && (dsp === 'band' || dsp === 'output.eq'))
      fail('Le traitement ' + family.name + ' n’a pas de titre de panneau.');
  }
  const params = new Set(bricks.flatMap((family) => family.params.map((param) => param.key)));
  for (const key of style.constants ?? [])
    if (!params.has(key)) fail('Constante d’un réglage absent du modèle : ' + key + '.');
  if (new Set(style.constants).size !== (style.constants ?? []).length) fail('Constante répétée.');
  for (const key of Object.keys(style.labels ?? {}))
    if (!params.has(key)) fail('Libellé d’un réglage absent du modèle : ' + key + '.');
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
