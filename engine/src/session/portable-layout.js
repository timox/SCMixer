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
const appearance = z.strictObject({
  label: name(24).optional(),
  color: z
    .string()
    .regex(/^#[0-9a-f]{6}$/i)
    .optional(),
  size: z.enum(['small', 'normal', 'large']).optional(),
  font: z.union([z.literal(11), z.literal(12), z.literal(14), z.literal(16)]).optional(),
});
const shapes = ['', 'dial', 'vertical', 'horizontal'];
const point = z.number().min(0).max(8192);
const extent = z.number().min(1).max(8192);
const frame = z.tuple([point, point, extent, extent]);
const color = z.string().regex(/^#[0-9a-f]{6}$/i);
const touchosc = z.strictObject({
  width: extent,
  height: extent,
  color: color.optional(),
  items: z.record(
    z
      .string()
      .regex(/^s\d+\.[A-Za-z0-9.]+$/)
      .max(80),
    z.strictObject({
      frame,
      shape: z.enum(shapes),
      inverted: z.literal(true).optional(),
      color: color.optional(),
    }),
  ),
  decorations: z
    .array(
      z.strictObject({
        frame,
        text: name(160).optional(),
        font: z.number().min(1).max(96).optional(),
        color: color.optional(),
      }),
    )
    .max(512),
});
const coordinate = [z.int().min(0).max(7), z.int().min(0).max(2047), z.enum([...shapes, 'number'])];
const layoutSchema = z.strictObject({
  touchosc: touchosc.optional(),
  console: z.literal(true).optional(),
  arrangement: z.enum(['mix', 'eq', 'compression']).optional(),
  verticalEq: z.boolean().optional(),
  labels: z
    .partialRecord(
      z.enum(labels),
      name(12).refine((s) => s.trim() === s),
    )
    .optional(),
  columnLabels: z.record(z.string().regex(/^(0|[1-9]\d{0,2})$/), name(32)).optional(),
  columnOrder: z.array(z.int().min(0).max(127)).max(128).optional(),
  studio: z.record(z.string(), z.union([z.tuple(coordinate), z.tuple([...coordinate, appearance])])).optional(),
});
const rev = z.string().regex(/^[a-f0-9]{64}$/);
export const LayoutRevision = z.strictObject({ revision: rev, layoutRevision: z.union([z.literal(''), rev]) });
export const LayoutSave = LayoutRevision.extend({ layout: layoutSchema, icon: z.base64().max(54616) });
export const TouchOscImport = LayoutRevision.extend({ file: z.base64().min(4).max(87384) });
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

function controls({ first, program }) {
  const inputs = first.length - 2;
  const result = new Map();
  for (let index = 0; index < first.length; index += 1) {
    const prefix = 's' + index + '.';
    const add = (names, allowed = shapes) => names.forEach((key) => result.set(prefix + key, allowed));
    add(['probe', 'meters', 'reset', 'mute'], ['']);
    add(['level']);
    if (index >= inputs) {
      add(['air', 'presence', 'bass']);
      continue;
    }
    add(['gain']);
    add(['cue'], ['']);
    let compressor = 0;
    for (const [kind, live] of program?.[index] ?? [
      [0, 1],
      [1, 1],
    ]) {
      if (kind === 0 && live) add(['air', 'presence', 'body', 'bass']);
      if (kind === 1 && live) {
        add(['filter'], ['']);
        add(['frequency', 'resonance']);
      }
      if (kind === 2) {
        const key = 'c' + compressor++ + '.';
        add([key + 'enabled'], ['']);
        for (const band of ['low', 'mid', 'high']) {
          const field = key + band + '.';
          add([field + 'bypass'], ['']);
          add(
            ['thresholdDb', 'slopeBelow', 'slopeAbove', 'attackMs', 'releaseMs'].map((param) => field + param),
            [...shapes, 'number'],
          );
        }
      }
    }
  }
  return result;
}

export function validatePortableLayout(profile, { layout, icon }) {
  if (layout.arrangement && !layout.console) fail('La disposition nécessite le gabarit Console.');
  const inputs = profile.first.length - 2;
  const order = layout.columnOrder;
  if (order && (order.length !== inputs || new Set(order).size !== inputs || order.some((i) => i >= inputs)))
    fail('La maquette doit contenir un ordre unique pour toutes les tranches.');
  if (Object.keys(layout.columnLabels ?? {}).some((key) => Number(key) >= inputs))
    fail('Un libellé de tranche ne correspond à aucune entrée.');
  const known = controls(profile);
  const occupied = new Set();
  for (const [key, [col, row, shape]] of Object.entries(layout.studio ?? {})) {
    if (!known.has(key)) fail('Commande absente du modèle : ' + key + '.');
    if (!known.get(key).includes(shape)) fail('Forme incompatible avec la commande ' + key + '.');
    if (layout.console && col >= 2) fail('La position de ' + key + ' doit rester dans sa tranche.');
    const [strip, section] = key.split('.');
    const group = section.match(/^c\d+$/)
      ? 'compression'
      : layout.console && ['filter', 'frequency', 'resonance'].includes(section)
        ? 'filter'
        : 'mixer';
    const position = [group, layout.console ? strip : '', col, row].join('/');
    if (occupied.has(position)) fail('Deux commandes occupent la même case : ' + key + '.');
    occupied.add(position);
  }
  if (layout.touchosc) {
    const { width, height, items, decorations } = layout.touchosc;
    const outside = ([x, y, w, h]) => x + w > width || y + h > height;
    if (!Object.keys(items).length) fail('La maquette TouchOSC doit contenir au moins une commande.');
    for (const [key, { frame, shape, inverted }] of Object.entries(items)) {
      if (!known.has(key)) fail('Commande TouchOSC absente du modèle : ' + key + '.');
      if (!known.get(key).includes(shape)) fail('Forme TouchOSC incompatible avec la commande ' + key + '.');
      if (inverted && !['vertical', 'horizontal'].includes(shape))
        fail('Inversion réservée à un fader TouchOSC : ' + key + '.');
      const [minWidth, minHeight] = key.endsWith('.probe') ? [136, 60] : [32, 30];
      if (frame[2] < minWidth || frame[3] < minHeight)
        fail(`Cadre TouchOSC trop petit pour ${key} : ${minWidth} × ${minHeight} pixels minimum.`);
      if (outside(frame)) fail('Commande TouchOSC hors de la page : ' + key + '.');
    }
    if (decorations.some(({ frame }) => outside(frame))) fail('Un décor TouchOSC dépasse les limites de la page.');
  }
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
