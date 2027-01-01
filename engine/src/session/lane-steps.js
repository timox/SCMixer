import { randomUUID } from 'node:crypto';
import { statSync } from 'node:fs';
import { isAbsolute } from 'node:path';
import { ApiError, parse } from '../contract/errors.js';
import {
  defaultLaneTone,
  defaultLaneClip,
  defaultLaneFile,
  defaultLaneRecord,
  LANE_LIMITS,
  wetPct,
  defaultWetPct,
  laneDepth,
  laneRange,
} from '../contract/lanes.js';
import { variantSettingsSchema, defaultSourceProcessing } from '../contract/schemas.js';

const stages = [
  'eq',
  'hp',
  'lp',
  'smoothing',
  'inputCompressor',
  'pitch',
  'bandCompressor',
  'laneClip',
  'laneTone',
  'laneFile',
  'laneRecord',
];
const labels = {
  laneTone: 'Signal de test · sinusoïde',
  laneClip: 'Écrêteur · franc / doux',
  laneFile: 'Lecteur de fichier · WAV, AIFF, FLAC',
  laneRecord: 'Enregistreur de fichier · WAV',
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

export function library(lanes, lane) {
  if (['entry', 'exit'].includes(lane.kind)) return [];
  const steps = lane.steps,
    band = lane.kind === 'band',
    depth = laneDepth(lanes, lane);
  const after = steps
    .filter(
      (s) =>
        s.type !== 'splitter' &&
        !(s.stage === 'input' && steps[1]?.mode === 'pairs') &&
        (s.stage !== 'mix' || lane.kind === 'output') &&
        (s.custom || s.settings?.inserted !== false),
    )
    .map((s) => s.id);
  if (band || lane.kind === 'bus' || lane.kind === 'output' || lane.kind === 'host') after.unshift(null);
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
  entries.push(
    { type: 'selector', label: 'Sélecteur A/B', after, pointsAfter },
    { type: 'selector', mode: 'wetDry', label: 'Wet/Dry', after, pointsAfter },
  );
  if (depth < LANE_LIMITS.maxDepth)
    entries.unshift(
      { type: 'splitter', label: 'Répartiteur de bandes', after },
      { type: 'splitter', mode: 'copy', label: 'Répartiteur parallèle · copie', after },
    );
  return entries;
}

export function locateStep(lane, stepId) {
  const index = lane.steps.findIndex((s) => s.id === stepId);
  if (index < 0) fail('NOT_FOUND', 'Étape inconnue dans ce couloir.');
  return { steps: lane.steps, index, step: lane.steps[index] };
}

export function customMoveTargets(lanes, lane, step) {
  if (step.mode === 'pairs') return [];
  const steps = lane.steps;
  const i = steps.indexOf(step);
  const moved = steps.slice(i, i + (step.type === 'splitter' ? 2 : 1));
  const remaining = steps.filter((s) => !moved.includes(s));
  return (library(lanes, lane)[0]?.after ?? []).filter((id) => {
    const index = remaining.findIndex((s) => s.id === id);
    if (id !== null && index < 0) return false;
    if (step.wetPct !== undefined && (id === null || id === step.pointB)) return false;
    const order = [...remaining.slice(0, index + 1), ...moved, ...remaining.slice(index + 1)];
    return order.every(
      (s, j) => s.type !== 'selector' || s.pointB === 'entry' || order.slice(0, j).some((p) => p.id === s.pointB),
    );
  });
}

export function moveCustomStep(lanes, lane, stepId, after) {
  const { step, steps, index } = locateStep(lane, stepId);
  if (!customMoveTargets(lanes, lane, step).includes(after)) fail('VALIDATION', 'Position incompatible.');
  const moved = steps.splice(index, step.type === 'splitter' ? 2 : 1);
  steps.splice(steps.findIndex((s) => s.id === after) + 1, 0, ...moved);
  return step;
}

function newBandLane(splitterId) {
  return { id: id('band'), kind: 'band', name: 'Bande', revision: 1, splitterId, steps: [], destinations: [] };
}

/** Insère une étape dans `lane` ; un répartiteur crée aussi ses couloirs de bande dans `session.lanes`. */
export function addLaneStep(session, lane, request, nyquist, effect, variant) {
  const chain = { steps: lane.steps };
  if (request.type === 'splitter' && laneDepth(session.lanes, lane) >= LANE_LIMITS.maxDepth)
    fail('MAX_DEPTH', 'Deux niveaux de découpage au maximum.');
  // La séparation des paires utilise les mêmes positions que la copie parallèle.
  const pairs = request.mode === 'pairs';
  const entry = library(session.lanes, lane).find(
    (e) =>
      e.type === request.type &&
      (variant || e.stage === request.stage) &&
      (e.type !== 'splitter' || (e.mode ?? 'bands') === (pairs ? 'copy' : (request.mode ?? 'bands'))),
  );
  if (!entry?.after.includes(request.after ?? null)) fail('VALIDATION', 'Position incompatible avec cette étape.');
  const position = request.after ? chain.steps.findIndex((s) => s.id === request.after) + 1 : 0;
  if (request.type === 'selector') {
    if (!entry.pointsAfter[request.after ?? ''].includes(request.pointB))
      fail('VALIDATION', 'Choisir un point B antérieur au même niveau.');
    const step = { id: id('step'), type: 'selector', pointB: request.pointB, selectedB: false, bypass: false };
    if (request.mode === 'wetDry') {
      if (!request.after || request.after === request.pointB)
        fail('VALIDATION', 'Choisir le signal direct avant le traitement.');
      step.wetPct = defaultWetPct;
    }
    chain.steps.splice(position, 0, step);
    return step;
  }
  if (request.type === 'vst3') {
    const step = {
      id: randomUUID(),
      type: 'vst3',
      bypass: false,
      ...(request.firstChannel && { firstChannel: request.firstChannel }),
      plugin: { classId: effect.cid, path: effect.path, name: effect.name },
    };
    chain.steps.splice(position, 0, step);
    return step;
  }
  if (request.type === 'processing') {
    const stage = variant?.stage ?? entry.stage;
    let settings = variant
      ? structuredClone(variant.settings)
      : stage === 'laneTone'
        ? defaultLaneTone()
        : stage === 'laneClip'
          ? defaultLaneClip()
          : stage === 'laneFile'
            ? defaultLaneFile()
            : stage === 'laneRecord'
              ? defaultLaneRecord()
              : defaultSourceProcessing()[stage];
    // Copie d'une étape (« Dupliquer vers un autre couloir ») : le type est instancié, puis reçoit les réglages
    // de l'étape copiée tels qu'au moment de la copie. Le modèle d'une variante reste celui de la variante.
    if (request.settings) {
      const { inserted, ...copied } = request.settings;
      if (variant && copied.model !== undefined && copied.model !== variant.model)
        fail('VALIDATION', 'Le modèle copié diffère de celui de la variante.');
      settings = parse(
        variantSettingsSchema(variant?.scope ?? 'source', stage),
        { ...settings, ...copied },
        'Réglages',
      );
    }
    if (stage === 'laneTone') settings.emitting = false;
    if (stage === 'laneFile') {
      settings.playing = false;
      checkLaneFile(settings.path);
    }
    if ('inserted' in settings) settings.inserted = true;
    const step = {
      id: id('step'),
      type: 'processing',
      custom: true,
      stage,
      model: variant?.model ?? settings.model ?? stage,
      bypass: ['laneTone', 'laneClip'].includes(stage),
      settings,
      ...(variant && { scope: variant.scope }),
      ...(variant && !variant.native && { variantId: variant.id, variant }),
    };
    chain.steps.splice(position, 0, step);
    return step;
  }
  const copy = pairs || request.mode === 'copy';
  const count = request.bands ?? (copy ? 2 : 3);
  if (pairs && count > LANE_LIMITS.maxPairs) fail('MAX_BANDS', `Séparation limitée à ${LANE_LIMITS.maxPairs} paires.`);
  if (!pairs && count > LANE_LIMITS.maxBands) fail('MAX_BANDS', 'Six bandes au maximum.');
  const [low, high] = laneRange(session.lanes, lane, nyquist);
  if (copy) {
    // Traitement parallèle : chaque branche reçoit le signal entier du couloir, sans filtre de séparation.
    if (request.cuts?.length) fail('VALIDATION', 'Un répartiteur parallèle n’a pas de coupure.');
    const splitterId = id('step');
    const created = Array.from({ length: count }, () => newBandLane(splitterId));
    const split = {
      id: splitterId,
      type: 'splitter',
      mode: request.mode,
      bypass: false,
      bands: created.map((band) => ({ laneId: band.id, fromHz: low, toHz: high })),
    };
    session.lanes.push(...created);
    chain.steps.splice(position, 0, split, { id: id('step'), type: 'sum', splitterId: split.id, bypass: false });
    return split;
  }
  let cuts =
    request.cuts ??
    (count === 2
      ? [1000]
      : count === 3
        ? [120, 2500]
        : Array.from({ length: count - 1 }, (_, i) => 80 * 100 ** (i / (count - 2))));
  if (!request.cuts && lane.kind === 'band' && (cuts[0] <= low || cuts.at(-1) >= high))
    fail('VALIDATION', 'Indiquer des fréquences de coupure à l’intérieur de la bande parente.');
  if (cuts.some((hz) => hz < LANE_LIMITS.minCutHz))
    fail('VALIDATION', `Coupure minimale : ${LANE_LIMITS.minCutHz} Hz.`);
  if (cuts.length !== count - 1 || cuts.some((hz, i) => !(hz > (i ? cuts[i - 1] : low) && hz < high)))
    fail('VALIDATION', 'Les coupures doivent être croissantes et à l’intérieur de la bande.');
  const edges = [low, ...cuts, high];
  const splitterId = id('step');
  const created = edges.slice(1).map(() => newBandLane(splitterId));
  const split = {
    id: splitterId,
    type: 'splitter',
    bypass: false,
    bands: created.map((band, i) => ({ laneId: band.id, fromHz: edges[i], toHz: edges[i + 1] })),
  };
  session.lanes.push(...created);
  chain.steps.splice(position, 0, split, { id: id('step'), type: 'sum', splitterId: split.id, bypass: false });
  return split;
}

/** Retire les couloirs de bande d'un répartiteur, et ceux de leurs propres répartiteurs. */
function dropBands(session, splitter) {
  for (const { laneId } of splitter.bands) {
    const band = session.lanes.find((l) => l.id === laneId);
    for (const step of band?.steps ?? []) if (step.type === 'splitter') dropBands(session, step);
    session.lanes = session.lanes.filter((l) => l.id !== laneId);
  }
}

// Le choix est atomique. Aucune branche contenant un traitement ne disparaît implicitement.
export function routePairs(session, lane, stepId, route, nyquist) {
  const input = lane.steps[0];
  const source = session.sources.find((s) => s.id === lane.sourceId);
  const n = source?.inputs?.length;
  if (
    lane.kind !== 'source' ||
    input?.stage !== 'input' ||
    input.id !== stepId ||
    !n ||
    n < 2 ||
    source.file ||
    source.inputs.some((p) => p.width !== 2)
  )
    fail('VALIDATION', 'Choisir une source avec plusieurs paires stéréo.');
  const current = lane.steps.find((s) => s.mode === 'pairs');
  if (current && route.mode === 'separate') {
    current.pairGain = route.gain;
    return;
  }
  if (current) {
    if (current.bands.some((b) => session.lanes.find((l) => l.id === b.laneId).steps.length))
      fail('VALIDATION', 'Retirez les traitements des branches avant de changer de routage.');
    removeLaneStep(session, lane, current.id);
  }
  delete input.inputFold;
  if (route.mode === 'sum') input.inputFold = route.gain;
  if (route.mode === 'separate') {
    const split = addLaneStep(session, lane, { type: 'splitter', mode: 'pairs', after: input.id, bands: n }, nyquist);
    split.pairGain = route.gain;
  }
}
export function removeLaneStep(session, lane, stepId) {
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
  if (step.type === 'splitter') dropBands(session, step);
}

export function editCut(session, lane, stepId, hz, remove) {
  const { step } = locateStep(lane, stepId);
  if (step.type !== 'splitter') fail('VALIDATION', 'Sélectionner un répartiteur.');
  if (['copy', 'pairs'].includes(step.mode)) fail('VALIDATION', 'Un répartiteur parallèle n’a pas de coupure.');
  const laneOf = (band) => session.lanes.find((l) => l.id === band.laneId);
  if (remove) {
    const index = step.bands.findIndex((b) => b.fromHz === hz);
    if (index < 1 || step.bands.length <= LANE_LIMITS.minBands) fail('VALIDATION', 'Conserver au moins deux bandes.');
    const right = step.bands[index],
      left = step.bands[index - 1];
    if (laneOf(right).steps.length)
      fail('VALIDATION', 'Retirer les traitements de la bande supérieure avant de retirer sa coupure.');
    left.toHz = right.toHz;
    step.bands.splice(index, 1);
    session.lanes = session.lanes.filter((l) => l.id !== right.laneId);
  } else {
    if (step.bands.length >= LANE_LIMITS.maxBands) fail('MAX_BANDS', 'Six bandes au maximum.');
    if (hz < LANE_LIMITS.minCutHz) fail('VALIDATION', `Coupure minimale : ${LANE_LIMITS.minCutHz} Hz.`);
    const index = step.bands.findIndex((b) => hz > b.fromHz && hz < b.toHz);
    if (index < 0) fail('VALIDATION', 'Choisir une fréquence à l’intérieur d’une bande.');
    const left = step.bands[index];
    if (laneOf(left).steps.some((s) => s.type === 'splitter'))
      fail('VALIDATION', 'Modifier d’abord le découpage imbriqué.');
    const band = newBandLane(step.id);
    session.lanes.push(band);
    step.bands.splice(index + 1, 0, { laneId: band.id, fromHz: hz, toHz: left.toHz });
    left.toHz = hz;
  }
}

/** Fichier lisible par le lecteur : chemin absolu, fichier existant ; l'extension est vérifiée par le schéma. */
export function checkLaneFile(path) {
  if (!path) return;
  if (!isAbsolute(path)) fail('VALIDATION', 'Indiquer le chemin complet du fichier audio.');
  let info;
  try {
    info = statSync(path);
  } catch {
    fail('VALIDATION', 'Fichier audio introuvable : ' + path);
  }
  if (!info.isFile()) fail('VALIDATION', 'Choisir un fichier audio, pas un dossier.');
}

export function editCustomStep(step, edit) {
  if ('bypass' in edit) step.bypass = edit.bypass;
  if (step.stage === 'laneTone' && step.bypass) {
    if (edit.settings?.emitting === true) fail('VALIDATION', 'Pour émettre, passer d’abord le signal de test à Actif.');
    step.settings.emitting = false;
  }
  if (edit.settings) {
    if (step.type === 'selector') {
      if (step.wetPct !== undefined) {
        if (Object.keys(edit.settings).length !== 1) fail('VALIDATION', 'Seul le dosage Wet/Dry est modifiable.');
        step.wetPct = parse(wetPct, edit.settings.wetPct, 'Wet/Dry');
        return;
      }
      if (Object.keys(edit.settings).length !== 1 || typeof edit.settings.selectedB !== 'boolean')
        fail('VALIDATION', 'Choisir A ou B avec selectedB.');
      step.selectedB = edit.settings.selectedB;
      return;
    }
    if (step.variant && edit.settings.model !== undefined && edit.settings.model !== step.model)
      fail('VALIDATION', 'Choisir une autre variante dans la bibliothèque pour changer de modèle.');
    const settings = { ...step.settings, ...edit.settings };
    if (step.stage === 'bandCompressor') {
      for (const key of ['low', 'mid', 'high', 'crossover']) {
        const part = edit.settings[key];
        if (part && typeof part === 'object' && !Array.isArray(part))
          settings[key] = { ...step.settings[key], ...part };
      }
    }
    step.settings = parse(variantSettingsSchema(step.scope ?? 'source', step.stage), settings, 'Réglages');
    step.model = step.settings.model ?? step.model;
    if (step.stage === 'laneFile' && 'path' in edit.settings) checkLaneFile(step.settings.path);
  }
}

/**
 * Remplace une étape ajoutée (copie de traitement, VST3) par une autre de la bibliothèque, à la même place,
 * en une seule révision : retrait puis insertion après l'étape qui la précédait.
 */
export function replaceLaneStep(session, lane, stepId, insert) {
  const { steps, index, step } = locateStep(lane, stepId);
  if (!(step.custom || step.type === 'vst3'))
    fail('VALIDATION', 'Une étape fixe ne se remplace pas : la contourner ou la retirer.');
  const after = steps[index - 1]?.id ?? null;
  // Keep the tap on the same connection when the upstream effect changes identity.
  const taps = steps.filter((s) => s.wetPct !== undefined && s.pointB === stepId);
  for (const tap of taps) tap.pointB = 'entry';
  removeLaneStep(session, lane, stepId);
  const replacement = insert(after);
  for (const tap of taps) tap.pointB = replacement.id;
  return replacement;
}
