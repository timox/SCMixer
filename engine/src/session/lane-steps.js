import { randomUUID } from 'node:crypto';
import { ApiError } from '../contract/errors.js';
import { LANE_LIMITS } from '../contract/lanes.js';
import { variantSettingsSchema, defaultSourceProcessing } from '../contract/schemas.js';
import { parse } from './session-model.js';

const stages = ['eq', 'hp', 'lp', 'smoothing', 'inputCompressor', 'pitch', 'bandCompressor'];
const labels = {
  eq: 'Égaliseur',
  hp: 'Passe-haut',
  lp: 'Passe-bas',
  smoothing: 'Lissage',
  inputCompressor: 'Compresseur d’entrée',
  pitch: 'Transposition',
  bandCompressor: 'Compresseur multibande',
};
const fail = (code, message) => {
  throw new ApiError(code, code === 'VALIDATION' ? 400 : code === 'NOT_FOUND' ? 404 : 409, message);
};
const id = (kind) => kind + '-' + randomUUID();

export function chains(lane) {
  const found = [];
  function visit(steps, band, depth) {
    found.push({ steps, band, depth });
    for (const step of steps)
      if (step.type === 'splitter') for (const child of step.bands) visit(child.steps, child, depth + 1);
  }
  visit(lane.steps, null, 0);
  return found;
}

export function library(lane, chain) {
  const { steps, band, depth } = chain;
  const after = steps
    .filter(
      (s) =>
        s.type !== 'splitter' &&
        s.stage !== 'mix' &&
        (band ||
          lane.kind !== 'output' ||
          s.custom ||
          s.type === 'sum' ||
          ['clipper', 'compressor', 'limiter'].includes(s.stage)) &&
        (s.custom || s.settings?.inserted !== false),
    )
    .map((s) => s.id);
  if (band || lane.kind === 'bus') after.unshift(null);
  if (!after.length) return [];
  const entries = stages.map((stage) => ({ type: 'processing', stage, label: labels[stage], after }));
  entries.push({ type: 'vst3', label: 'Effet VST3', after });
  const pointsAfter = Object.fromEntries(
    after.map((anchor) => {
      const index = steps.findIndex((s) => s.id === anchor);
      return [
        anchor ?? '',
        [
          'entry',
          ...steps
            .slice(0, index + 1)
            .filter((s) => after.includes(s.id))
            .map((s) => s.id),
        ],
      ];
    }),
  );
  entries.push({ type: 'selector', label: 'Sélecteur A/B', after, pointsAfter });
  if (depth < LANE_LIMITS.maxDepth) entries.unshift({ type: 'splitter', label: 'Répartiteur de bandes', after });
  return entries;
}

export function locateStep(lane, stepId) {
  for (const chain of chains(lane)) {
    const index = chain.steps.findIndex((s) => s.id === stepId);
    if (index >= 0) return { ...chain, index, step: chain.steps[index] };
  }
  fail('NOT_FOUND', 'Étape inconnue dans ce couloir.');
}

export function customMoveTargets(lane, chain, step) {
  const steps = chain.steps;
  const i = steps.indexOf(step);
  const moved = steps.slice(i, i + (step.type === 'splitter' ? 2 : 1));
  const remaining = steps.filter((s) => !moved.includes(s));
  return (library(lane, chain)[0]?.after ?? []).filter((id) => {
    const index = remaining.findIndex((s) => s.id === id);
    if (index < 0 || !id) return false;
    const order = [...remaining.slice(0, index + 1), ...moved, ...remaining.slice(index + 1)];
    return order.every(
      (s, j) => s.type !== 'selector' || s.pointB === 'entry' || order.slice(0, j).some((p) => p.id === s.pointB),
    );
  });
}

function range(chain, nyquist) {
  return [chain.band?.fromHz ?? 0, Math.min(chain.band?.toHz ?? nyquist, nyquist)];
}

export function addLaneStep(lane, request, nyquist, effect, variant) {
  const chain = chains(lane).find((c) => (c.band?.id ?? null) === (request.bandId ?? null));
  if (!chain) fail('NOT_FOUND', 'Bande inconnue.');
  if (request.type === 'splitter' && chain.depth >= LANE_LIMITS.maxDepth)
    fail('MAX_DEPTH', 'Deux niveaux de découpage au maximum.');
  const entry = library(lane, chain).find((e) => e.type === request.type && (variant || e.stage === request.stage));
  if (!entry?.after.includes(request.after ?? null)) fail('VALIDATION', 'Position incompatible avec cette étape.');
  const position = request.after ? chain.steps.findIndex((s) => s.id === request.after) + 1 : 0;
  if (request.type === 'selector') {
    if (!entry.pointsAfter[request.after ?? ''].includes(request.pointB))
      fail('VALIDATION', 'Choisir un point B antérieur au même niveau.');
    const step = { id: id('step'), type: 'selector', pointB: request.pointB, selectedB: false, bypass: false };
    chain.steps.splice(position, 0, step);
    return step;
  }
  if (request.type === 'vst3') {
    const step = {
      id: randomUUID(),
      type: 'vst3',
      bypass: false,
      plugin: { classId: effect.cid, path: effect.path, name: effect.name },
    };
    chain.steps.splice(position, 0, step);
    return step;
  }
  if (request.type === 'processing') {
    const stage = variant?.stage ?? entry.stage;
    const settings = variant ? structuredClone(variant.settings) : defaultSourceProcessing()[stage];
    if ('inserted' in settings) settings.inserted = true;
    const step = {
      id: id('step'),
      type: 'processing',
      custom: true,
      stage,
      model: variant?.model ?? settings.model ?? stage,
      bypass: false,
      settings,
      ...(variant && { scope: variant.scope }),
      ...(variant && !variant.native && { variantId: variant.id, variant }),
    };
    chain.steps.splice(position, 0, step);
    return step;
  }
  const count = request.bands ?? 3;
  if (count > LANE_LIMITS.maxBands) fail('MAX_BANDS', 'Six bandes au maximum.');
  const [low, high] = range(chain, nyquist);
  let cuts =
    request.cuts ??
    (count === 2
      ? [1000]
      : count === 3
        ? [120, 2500]
        : Array.from({ length: count - 1 }, (_, i) => 80 * 100 ** (i / (count - 2))));
  if (!request.cuts && chain.band && (cuts[0] <= low || cuts.at(-1) >= high))
    fail('VALIDATION', 'Indiquer des fréquences de coupure à l’intérieur de la bande parente.');
  if (cuts.length !== count - 1 || cuts.some((hz, i) => !(hz > (i ? cuts[i - 1] : low) && hz < high)))
    fail('VALIDATION', 'Les coupures doivent être croissantes et à l’intérieur de la bande.');
  const edges = [low, ...cuts, high];
  const split = {
    id: id('step'),
    type: 'splitter',
    bypass: false,
    bands: edges.slice(1).map((toHz, i) => ({ id: id('band'), fromHz: edges[i], toHz, steps: [] })),
  };
  chain.steps.splice(position, 0, split, { id: id('step'), type: 'sum', splitterId: split.id, bypass: false });
  return split;
}

export function removeLaneStep(lane, stepId) {
  const { steps, index, step } = locateStep(lane, stepId);
  if (step.type === 'sum') fail('SUM_REQUIRED', 'La somme appartient au répartiteur.');
  if (!['vst3', 'splitter', 'selector'].includes(step.type) && !step.custom)
    fail('VALIDATION', 'Cette étape appartient à la chaîne native.');
  if (
    steps.some(
      (s) =>
        s.type === 'selector' &&
        (s.pointB === step.id || (step.type === 'splitter' && s.pointB === steps[index + 1].id)),
    )
  )
    fail('VALIDATION', 'Choisir un autre point B avant de retirer cette étape.');
  steps.splice(index, step.type === 'splitter' ? 2 : 1);
}

export function editCut(lane, stepId, hz, remove) {
  const { step } = locateStep(lane, stepId);
  if (step.type !== 'splitter') fail('VALIDATION', 'Sélectionner un répartiteur.');
  if (remove) {
    const index = step.bands.findIndex((b) => b.fromHz === hz);
    if (index < 1 || step.bands.length <= LANE_LIMITS.minBands) fail('VALIDATION', 'Conserver au moins deux bandes.');
    const right = step.bands[index],
      left = step.bands[index - 1];
    if (right.steps.length || right.splitter)
      fail('VALIDATION', 'Déplacer ou retirer les traitements de la bande supérieure avant de retirer sa coupure.');
    left.toHz = right.toHz;
    step.bands.splice(index, 1);
  } else {
    if (step.bands.length >= LANE_LIMITS.maxBands) fail('MAX_BANDS', 'Six bandes au maximum.');
    const index = step.bands.findIndex((b) => hz > b.fromHz && hz < b.toHz);
    if (index < 0) fail('VALIDATION', 'Choisir une fréquence à l’intérieur d’une bande.');
    const left = step.bands[index];
    if (left.steps.some((s) => s.type === 'splitter') || left.splitter)
      fail('VALIDATION', 'Modifier d’abord le découpage imbriqué.');
    step.bands.splice(index + 1, 0, { id: id('band'), fromHz: hz, toHz: left.toHz, steps: [] });
    left.toHz = hz;
  }
}

export function editCustomStep(step, edit) {
  if ('bypass' in edit) step.bypass = edit.bypass;
  if (edit.settings) {
    if (step.type === 'selector') {
      if (Object.keys(edit.settings).length !== 1 || typeof edit.settings.selectedB !== 'boolean')
        fail('VALIDATION', 'Choisir A ou B avec selectedB.');
      step.selectedB = edit.settings.selectedB;
      return;
    }
    if (step.variant && edit.settings.model !== undefined && edit.settings.model !== step.model)
      fail('VALIDATION', 'Choisir une autre variante dans la bibliothèque pour changer de modèle.');
    step.settings = parse(
      variantSettingsSchema(step.scope ?? 'source', step.stage),
      { ...step.settings, ...edit.settings },
      'Réglages',
    );
    step.model = step.settings.model ?? step.model;
  }
}
