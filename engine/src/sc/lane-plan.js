import { isDeepStrictEqual } from 'node:util';
import { EQ_EXTRA_BANDS } from '../contract/schemas.js';

/*
 * Plan des nœuds fixes d'un couloir : liste ordonnée des nœuds scsynth qu'il doit contenir,
 * calculée sans état à partir des couloirs. `planDiff` compare deux plans et produit les opérations
 * élémentaires (créer, retirer, déplacer, régler, remplacer avec fondu).
 *
 * Ce plan est consommé par commands.js ; lane-splitters.js installe les autres étapes. Chaque nœud :
 *   - id : identifiant stable (étape du couloir, ou étape + suffixe quand une étape porte plusieurs nœuds) ;
 *   - def : SynthDef de base (sans largeur) ; un changement impose un remplacement ;
 *   - values : réglages transmis au nœud (convertis en contrôles par l'interpréteur SC) ;
 *   - fixed : réglages lus à la création du UGen ; un changement impose un remplacement ;
 *   - key : nœud fixe d'une source ou d'une sortie, clé de `nodes` dans sc/graph.scd.
 */

const SOURCE_MOVABLE = new Set(['smoothing', 'inputCompressor']);
const OUTPUT_BASE = ['mix', 'eq', 'infraHpf', 'sideHpf', 'clipper'];
const COMPRESSOR_DEFS = {
  Compander: 'mx_output_compander',
  CompanderD: 'mx_output_companderD',
  FaustRMS: 'mx_output_faustRMS',
};

/** Reprise de ~mxEqKind : EQ neutre (valeurs exactes, aucun seuil) → nœud direct sans traitement. */
export function eqKind(values) {
  const neutral =
    ['low', 'mid', 'high'].every((k) => values[k] === 0.5) &&
    ['lowMul', 'midMul', 'highMul'].every((k) => values[k] === 1) &&
    ['lowAdd', 'midAdd', 'highAdd'].every((k) => values[k] === 0) &&
    ['lowMute', 'midMute', 'highMute', 'lowSolo', 'midSolo', 'highSolo'].every((k) => !values[k]) &&
    EQ_EXTRA_BANDS.every((band) => !values[band + 'Enabled']);
  return neutral ? 'eqdirect' : 'eq';
}

function node(id, def, values, fixed, key) {
  return { id, def, values, fixed, key };
}

/** Étages facultatifs d'une source : absents de scsynth quand `inserted` vaut false (couloir vide). */
const SOURCE_OPTIONAL = new Set(['smoothing', 'inputCompressor', 'eq', 'hp', 'lp', 'pitch', 'bandCompressor']);

function sourceStageNodes(step) {
  const values = SOURCE_OPTIONAL.has(step.stage)
    ? { ...step.settings, mxFirst: (step.channels?.first ?? 1) - 1, mxCount: step.channels?.width ?? 256 }
    : step.settings;
  if (SOURCE_OPTIONAL.has(step.stage) && values.inserted === false) return [];
  switch (step.stage) {
    case 'input': {
      const { gain, dcBlock = false, controlLag, ...read } = values;
      return [
        node(step.id + '/read', 'in', { ...read, controlLag }, {}, 'input'),
        node(step.id + '/gain', 'inputGain', { gain, dcBlock, controlLag }, {}, 'inputGain'),
      ];
    }
    case 'eq':
      return [node(step.id, eqKind(values), values, {}, 'eq')];
    case 'hp':
    case 'lp':
      if (values.inserted !== true) return [];
      return [node(step.id, step.stage + values.model, values, {}, step.stage)];
    case 'pitch':
      return [node(step.id, 'pitch', values, { windowSize: values.windowSize }, 'pitch')];
    case 'bandCompressor':
      return [node(step.id, 'dyn', values, {}, 'dyn')];
    default:
      return [node(step.id, step.stage, values, {}, step.stage)];
  }
}

/**
 * Nœuds fixes d'une source, dans l'ordre d'exécution.
 * La lecture des entrées vient en tête, le gain d'entrée juste avant le premier étage fixe
 * qui n'est ni la prise ni un étage déplaçable (lissage, compresseur d'entrée).
 */
export function sourceFixedPlan(lane) {
  const nodes = [];
  let gain = null;
  for (const step of lane.steps) {
    if (step.type !== 'processing' || step.custom) continue;
    if (step.stage === 'input') {
      const [read, gainNode] = sourceStageNodes(step);
      nodes.push(read);
      gain = gainNode;
      continue;
    }
    if (gain && !SOURCE_MOVABLE.has(step.stage)) {
      nodes.push(gain);
      gain = null;
    }
    nodes.push(...sourceStageNodes(step));
  }
  if (gain) nodes.push(gain);
  return nodes;
}

/** Nœuds fixes d'une sortie : un nœud par traitement. */
export function outputFixedPlan(lane) {
  const nodes = [];
  for (const step of lane.steps) {
    if (step.type !== 'processing' || step.custom) continue;
    if (OUTPUT_BASE.includes(step.stage)) {
      nodes.push(node(step.id, 'mx_output_' + step.stage, step.settings, {}, step.stage));
      continue;
    }
    const values = step.settings;
    if (values.inserted !== true) continue;
    if (step.stage === 'compressor') {
      const def = COMPRESSOR_DEFS[values.model];
      if (!def) throw new Error(`Modèle de compresseur inconnu : ${values.model}`);
      nodes.push(node(step.id, def, values, {}, 'compressor'));
    } else if (step.stage === 'limiter') {
      nodes.push(node(step.id, 'mx_output_limiter', values, { durMs: values.durMs }, 'limiter'));
    }
  }
  return nodes;
}

/** Positions conservées : plus longue sous-suite croissante des positions d'origine (les autres nœuds bougent). */
function stableIds(common, beforeIndex) {
  const positions = common.map((id) => beforeIndex.get(id));
  const tails = [];
  const prev = new Array(positions.length).fill(-1);
  positions.forEach((p, i) => {
    let lo = 0;
    let hi = tails.length;
    while (lo < hi) {
      const mid = (lo + hi) >> 1;
      if (positions[tails[mid]] < p) lo = mid + 1;
      else hi = mid;
    }
    if (lo > 0) prev[i] = tails[lo - 1];
    tails[lo] = i;
  });
  const keep = new Set();
  for (let i = tails.length ? tails[tails.length - 1] : -1; i >= 0; i = prev[i]) keep.add(common[i]);
  return keep;
}

function changedValues(before, after) {
  const changed = {};
  for (const key of new Set([...Object.keys(before), ...Object.keys(after)])) {
    if (!isDeepStrictEqual(before[key], after[key])) changed[key] = after[key];
  }
  return changed;
}

/**
 * Opérations qui font passer scsynth du plan `before` au plan `after`, dans l'ordre d'application
 * (retraits d'abord, puis chaque nœud dans l'ordre cible) :
 *   { op: 'free', id }                       retrait (fondu de sortie à la charge de l'interpréteur) ;
 *   { op: 'replace', id, def, values }       nouveau nœud à la même place, fondu enchaîné ;
 *   { op: 'move', id, after }                déplacement juste après `after` (null : en tête) ;
 *   { op: 'create', id, def, values, after } création juste après `after` (null : en tête) ;
 *   { op: 'set', id, values }                réglages modifiés seulement.
 * Un plan identique donne une liste vide.
 */
export function planDiff(before, after) {
  const ops = [];
  const beforeById = new Map(before.map((n) => [n.id, n]));
  const afterIds = new Set(after.map((n) => n.id));
  for (const n of before) if (!afterIds.has(n.id)) ops.push({ op: 'free', id: n.id });

  const common = after.filter((n) => beforeById.has(n.id)).map((n) => n.id);
  const keep = stableIds(common, new Map(before.map((n, i) => [n.id, i])));
  // Parcours dans l'ordre cible : le prédécesseur de chaque nœud est déjà à sa place.
  after.forEach((n, i) => {
    const anchor = i === 0 ? null : after[i - 1].id;
    const old = beforeById.get(n.id);
    if (!old) {
      ops.push({ op: 'create', id: n.id, def: n.def, values: n.values, after: anchor });
      return;
    }
    if (!keep.has(n.id)) ops.push({ op: 'move', id: n.id, after: anchor });
    if (old.def !== n.def || !isDeepStrictEqual(old.fixed, n.fixed)) {
      ops.push({ op: 'replace', id: n.id, def: n.def, values: n.values });
      return;
    }
    const values = changedValues(old.values, n.values);
    if (Object.keys(values).length) ops.push({ op: 'set', id: n.id, values });
  });
  return ops;
}
