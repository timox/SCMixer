import { z } from 'zod';
import { ProcessingVariantSnapshot } from './schemas.js';

const id = z.string().min(1);
export const LANE_LIMITS = Object.freeze({
  minBands: 2,
  maxBands: 6,
  maxDepth: 2,
  minDestinations: 1,
  sumRequired: true,
  cyclesAllowed: false,
});
const base = { id, bypass: z.boolean() };
export const PHYSICAL_PAIRS = [1, 3, 5, 7];
const channel = z.number().int().positive();
const channelMap = z.array(z.strictObject({ from: channel, to: channel })).min(1);
export const LaneDestination = z.discriminatedUnion('kind', [
  z.strictObject({
    kind: z.literal('lane'),
    laneId: id,
    levelDb: z.number(),
    mute: z.boolean(),
    channelMap: channelMap.optional(),
  }),
  z.strictObject({
    kind: z.literal('physical'),
    firstChannel: z.union(PHYSICAL_PAIRS.map((n) => z.literal(n))),
    width: z.literal(2),
    levelDb: z.number().optional(),
    mute: z.boolean().optional(),
  }),
]);

const splitter = z.strictObject({
  ...base,
  type: z.literal('splitter'),
  get bands() {
    return z.array(band).min(LANE_LIMITS.minBands).max(LANE_LIMITS.maxBands);
  },
});
const band = z.strictObject({
  id,
  fromHz: z.number().min(0),
  toHz: z.number().positive(),
  solo: z.boolean().optional(),
  get steps() {
    return z.array(LaneStep);
  },
  get splitter() {
    return splitter.optional();
  },
});
export const LaneStep = z.discriminatedUnion('type', [
  z.strictObject({
    ...base,
    type: z.literal('processing'),
    stage: id,
    model: id,
    variantId: id.optional(),
    settings: z.record(z.string(), z.json()),
    custom: z.literal(true).optional(),
    scope: z.enum(['output', 'source']).optional(),
    variant: z.lazy(() => ProcessingVariantSnapshot).optional(),
  }),
  z.strictObject({
    ...base,
    type: z.literal('vst3'),
    plugin: z.strictObject({
      classId: id,
      path: id,
      name: id,
      state: z.base64().optional(),
      parameters: z.array(z.number().min(0).max(1)).optional(),
    }),
  }),
  splitter,
  z.strictObject({ ...base, type: z.literal('sum'), splitterId: id }),
  z.strictObject({ ...base, type: z.literal('selector'), pointB: id, selectedB: z.boolean().default(false) }),
]);
const common = {
  id,
  name: id,
  revision: z.number().int().min(1),
  steps: z.array(LaneStep),
  solo: z.boolean().optional(),
  mute: z.boolean().optional(),
  destinations: z.array(LaneDestination).min(LANE_LIMITS.minDestinations),
};
export const Lane = z.discriminatedUnion('kind', [
  z.strictObject({ ...common, kind: z.literal('source'), sourceId: id }),
  z.strictObject({ ...common, kind: z.literal('bus'), width: channel }),
  z.strictObject({ ...common, kind: z.literal('output'), outputId: z.enum(['master', 'cue']) }),
]);

export function reaches(lanes, id, target, seen = new Set()) {
  if (id === target) return true;
  if (seen.has(id)) return false;
  seen.add(id);
  return lanes
    .find((l) => l.id === id)
    ?.destinations.some((d) => d.kind === 'lane' && reaches(lanes, d.laneId, target, seen));
}
export function routingIssue(lanes, lane, rows, sourceWidth) {
  if (!rows.length) return ['NO_DESTINATION', 'Conserver au moins une destination.'];
  const used = new Set();
  for (const row of rows) {
    const key = row.laneId ?? row.firstChannel;
    if (used.has(key) || !Number.isFinite(Math.fround(10 ** ((row.levelDb ?? 0) / 20))))
      return ['VALIDATION', 'Choisir des destinations distinctes et un gain représentable.'];
    used.add(key);
    if (lane.kind === 'output' && row.kind === 'physical') continue;
    const target = lanes.find((l) => l.id === row.laneId);
    if (lane.kind === 'output' || row.kind !== 'lane' || !target || target.kind === 'source')
      return ['VALIDATION', 'Destination incompatible.'];
    if (reaches(lanes, target.id, lane.id)) return ['CYCLE', 'Créerait une boucle.'];
    if (lane.kind === 'bus' || target.kind === 'bus') {
      const pairs = new Set();
      if (
        !row.channelMap?.length ||
        row.channelMap.some(({ from, to }) => {
          const pair = from + '/' + to;
          if (from > (lane.width ?? sourceWidth ?? Infinity) || to > (target.width ?? 2) || pairs.has(pair))
            return true;
          pairs.add(pair);
          return false;
        })
      )
        return ['VALIDATION', 'Affecter explicitement les canaux dans les largeurs disponibles, sans doublons.'];
    } else if (row.channelMap) return ['VALIDATION', 'La matrice de canaux concerne les envois de bus.'];
  }
}

export const Lanes = z.array(Lane).superRefine((lanes, ctx) => {
  const identities = new Set(),
    owners = new Set();
  function unique(value, path) {
    if (identities.has(value))
      ctx.addIssue({ code: 'custom', path, message: 'Identifiant de couloir, étape ou bande dupliqué.' });
    identities.add(value);
  }
  function visit(step, depth, path) {
    unique(step.id, [...path, 'id']);
    if (step.type !== 'splitter') return;
    if (depth >= LANE_LIMITS.maxDepth)
      ctx.addIssue({ code: 'custom', path, message: 'Deux niveaux de découpage au maximum.' });
    step.bands.forEach((b, i) => {
      const prefix = [...path, 'bands', i];
      unique(b.id, [...prefix, 'id']);
      if (b.fromHz >= b.toHz) ctx.addIssue({ code: 'custom', path: prefix, message: 'Intervalle de bande invalide.' });
      visitChain(b.steps, depth + 1, [...prefix, 'steps'], b.splitter);
      if (b.splitter) visit(b.splitter, depth + 1, [...prefix, 'splitter']);
    });
  }
  function visitChain(steps, depth, path, nestedSplitter) {
    let pending = nestedSplitter?.id;
    for (const [j, step] of steps.entries()) {
      if (
        step.type === 'selector' &&
        step.pointB !== 'entry' &&
        !steps.slice(0, j).some((s) => s.id === step.pointB && s.type !== 'splitter')
      )
        ctx.addIssue({
          code: 'custom',
          path: [...path, j, 'pointB'],
          message: 'Le point B doit précéder le sélecteur au même niveau.',
        });
      if (pending ? step.type !== 'sum' || step.splitterId !== pending : step.type === 'sum')
        ctx.addIssue({
          code: 'custom',
          path: [...path, j],
          message: 'Chaque répartiteur doit être suivi de sa propre somme.',
        });
      visit(step, depth, [...path, j]);
      pending = step.type === 'splitter' ? step.id : undefined;
    }
    if (pending) ctx.addIssue({ code: 'custom', path, message: 'Somme manquante après le répartiteur.' });
  }
  lanes.forEach((lane, i) => {
    unique(lane.id, [i, 'id']);
    if (lane.kind !== 'bus') {
      const owner = lane.kind + ':' + (lane.sourceId ?? lane.outputId);
      if (owners.has(owner))
        ctx.addIssue({ code: 'custom', path: [i], message: 'Couloir de source ou de sortie dupliqué.' });
      owners.add(owner);
    }
    visitChain(lane.steps, 0, [i, 'steps']);
    const issue = routingIssue(lanes, lane, lane.destinations);
    if (issue) ctx.addIssue({ code: 'custom', path: [i, 'destinations'], message: issue[1] });
  });
});
