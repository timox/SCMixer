import { isDeepStrictEqual } from 'node:util';

/*
 * Plan d'un couloir (lot 2a du modèle couloir) : liste ordonnée des nœuds scsynth qu'il doit contenir,
 * calculée sans état à partir des couloirs. `planDiff` compare deux plans et produit les opérations
 * élémentaires (créer, retirer, déplacer, régler, remplacer avec fondu).
 *
 * Ce module reproduit les règles du graphe SuperCollider actuel (sc/graph.scd) ; il n'est pas encore
 * branché. Chaque nœud :
 *   - id : identifiant stable (étape du couloir, ou étape + suffixe quand une étape porte plusieurs nœuds) ;
 *   - def : SynthDef de base (sans largeur) ou révision de variante ; un changement impose un remplacement ;
 *   - values : réglages transmis au nœud (convertis en contrôles par l'interpréteur SC) ;
 *   - fixed : réglages lus à la création du UGen ; un changement impose un remplacement ;
 *   - key : nœud fixe d'une source ou d'une sortie, clé de `nodes` dans sc/graph.scd (absent pour les autres nœuds).
 */

const SOURCE_MOVABLE = new Set(['smoothing', 'inputCompressor']);
const OUTPUT_BASE = ['mix', 'eq', 'infraHpf', 'sideHpf', 'clipper'];
const COMPRESSOR_DEFS = {
  Compander: 'mx_output_compander',
  CompanderD: 'mx_output_companderD',
  FaustRMS: 'mx_output_faustRMS',
};
const EQ_EXTRA_BANDS = ['band1', 'band2', 'band3'];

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

function node(id, def, values, fixed = {}, key) {
  return { id, def, values, fixed, ...(key && { key }) };
}

/** Étages facultatifs d'une source : absents de scsynth quand `inserted` vaut false (couloir vide). */
const SOURCE_OPTIONAL = new Set(['smoothing', 'inputCompressor', 'eq', 'hp', 'lp', 'pitch', 'bandCompressor']);

/** L'égaliseur contourné coupe aussi les filtres, à condition d'être présent dans la chaîne. */
export function eqBypassesFilters(eq) {
  return !!eq && eq.inserted !== false && eq.bypass === true;
}

function sourceStageNodes(step, eqSettings, options) {
  const values = step.settings;
  const def = (base) => (options.variants ? (step.variant?.def ?? base) : base);
  const key = (name) => (step.custom ? undefined : name);
  if (SOURCE_OPTIONAL.has(step.stage) && values.inserted === false) return [];
  switch (step.stage) {
    case 'input': {
      const { gain, dcBlock = false, controlLag, ...read } = values;
      return [
        node(step.id + '/read', 'in', { ...read, controlLag }, {}, key('input')),
        node(step.id + '/gain', 'inputGain', { gain, dcBlock, controlLag }, {}, key('inputGain')),
      ];
    }
    case 'eq':
      return [node(step.id, def(eqKind(values)), values, {}, key('eq'))];
    case 'hp':
    case 'lp':
      if (values.inserted !== true) return [];
      return [
        node(
          step.id,
          def(step.stage + values.model),
          eqBypassesFilters(eqSettings) ? { ...values, enabled: false } : values,
          {},
          key(step.stage),
        ),
      ];
    case 'pitch':
      return [node(step.id, def('pitch'), values, { windowSize: values.windowSize }, key('pitch'))];
    case 'bandCompressor':
      return [node(step.id, def('dyn'), values, {}, key('dyn'))];
    default:
      return [node(step.id, def(step.stage), values, {}, key(step.stage))];
  }
}

/**
 * Nœuds d'un couloir de source, dans l'ordre d'exécution. Reprend ~mxCreateSource, la règle d'ordre de l'ancien ~mxOrderSource et
 * l'ancrage des blocs de couloir : la lecture des entrées vient en tête, le gain d'entrée juste avant le
 * premier étage fixe qui n'est ni la prise ni un étage déplaçable (lissage, compresseur d'entrée), et une
 * étape copiée ou structurelle juste avant l'étage fixe qui la suit.
 */
function sourcePlan(lane, options) {
  const nodes = [];
  const eq = lane.steps.find((s) => s.type === 'processing' && !s.custom && s.stage === 'eq')?.settings;
  let gain = null;
  let pending = [];
  for (const step of lane.steps) {
    if (step.type !== 'processing' || step.custom) {
      if (step.type !== 'processing') pending.push(opaque(step));
      else if (!step.bypass) pending.push(...sourceStageNodes(step, eq, options));
      continue;
    }
    if (step.stage === 'input') {
      const [read, gainNode] = sourceStageNodes(step, eq, options);
      nodes.push(...pending, read);
      pending = [];
      gain = gainNode;
      continue;
    }
    if (gain && !SOURCE_MOVABLE.has(step.stage)) {
      nodes.push(gain);
      gain = null;
    }
    nodes.push(...pending, ...sourceStageNodes(step, eq, options));
    pending = [];
  }
  if (gain) nodes.push(gain);
  return [...nodes, ...pending];
}

/** Sorties : un noeud par traitement. */
function outputPlan(lane, options) {
  const variantDef = (step, base) => (options.variants ? (step.variant?.def ?? base) : base);
  const nodes = [];
  for (const step of lane.steps) {
    if (step.type !== 'processing') {
      nodes.push(opaque(step));
      continue;
    }
    if (step.custom) {
      if (!step.bypass) nodes.push(node(step.id, variantDef(step, step.stage), step.settings));
      continue;
    }
    if (OUTPUT_BASE.includes(step.stage)) {
      nodes.push(node(step.id, 'mx_output_' + step.stage, step.settings, {}, step.stage));
      continue;
    }
    const values = step.settings;
    if (values.inserted !== true) continue;
    if (step.stage === 'compressor') {
      const def = COMPRESSOR_DEFS[values.model];
      if (!def) throw new Error(`Modèle de compresseur inconnu : ${values.model}`);
      nodes.push(node(step.id, variantDef(step, def), values, {}, 'compressor'));
    } else if (step.stage === 'limiter') {
      nodes.push(node(step.id, variantDef(step, 'mx_output_limiter'), values, { durMs: values.durMs }, 'limiter'));
    }
  }
  return nodes;
}

/** Étapes structurelles (répartiteur, sélecteur, VST3) : nœud opaque, remplacé dès que son contenu change (lot 2d). */
function opaque(step) {
  const { id, type, ...content } = step;
  return node(id, type, content);
}

/**
 * Plan d'un couloir : liste ordonnée des nœuds. `variants: false` garde la SynthDef de base des étages
 * (les révisions de variantes sont installées par variantSessionCode).
 */
export function lanePlan(lane, { variants = true } = {}) {
  const options = { variants };
  if (lane.kind === 'source') return sourcePlan(lane, options);
  if (lane.kind === 'output') return outputPlan(lane, options);
  return lane.steps.map(opaque);
}

/** Nœuds fixes d'une sortie (ceux de `~mxOutputs[sortie][\nodes]`), SynthDefs de base. */
export function outputFixedPlan(lane) {
  return lanePlan(lane, { variants: false }).filter((n) => n.key);
}

/** Nœuds fixes d'une source (ceux de `source[\nodes]`), SynthDefs de base. */
export function sourceFixedPlan(lane) {
  return lanePlan(lane, { variants: false }).filter((n) => n.key);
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
