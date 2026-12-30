import { MAX_CHANNELS } from './channel-limits.js';
import { z } from 'zod';

// The existing input compressor reads exactly one external key channel in its portable SynthDef.
export const HOST_SIDECHAIN = Object.freeze({ stage: 'inputCompressor', width: 1 });
// Le même étage stéréo que Master et Cue, insérable sur le bus hôte.
export const HOST_EQUALIZER = Object.freeze({ id: 'output.eq', stage: 'eq', scope: 'output', width: 2 });
const id = z.string().min(1);
export const LANE_LIMITS = Object.freeze({
  minBands: 2,
  maxBands: 6,
  maxPairs: 8,
  maxDepth: 2,
  // Niveau d'une branche dans la somme (choix SCMixer du 15 décembre 2026, à valider) : -60 dB vaut silence
  // à l'oreille, +12 dB laisse de quoi remonter une branche très atténuée par son traitement.
  minBandLevelDb: -60,
  maxBandLevelDb: 12,
  bandLevelStepDb: 0.5,
  // Plancher des coupures du répartiteur (choix SCMixer du 13 décembre 2026, pas une contrainte de
  // SuperCollider) : en dessous de 20 Hz, un filtre Linkwitz-Riley n'isole aucune bande audible.
  minCutHz: 20,
  minDestinations: 0,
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

// Le répartiteur porte ses coupures et désigne un couloir de nature « band » par bande. En mode « copy »
// (traitement parallèle), chaque branche reçoit le signal entier : pas de coupure, toutes les branches
// couvrent l'intervalle du couloir parent, et leur niveau dans la somme se règle par branche (levelDb).
export const SPLITTER_MODES = ['bands', 'copy'];
export const pairGain = z.enum(['unity', 'average']);
export const splitterStep = z
  .strictObject({
    ...base,
    type: z.literal('splitter'),
    mode: z.enum([...SPLITTER_MODES, 'pairs']).optional(),
    pairGain: pairGain.optional(),
    bands: z
      .array(z.strictObject({ laneId: id, fromHz: z.number().min(0), toHz: z.number().positive() }))
      .min(LANE_LIMITS.minBands)
      .max(Math.max(LANE_LIMITS.maxBands, LANE_LIMITS.maxPairs)),
  })
  .refine((step) => step.bands.length <= (step.mode === 'pairs' ? LANE_LIMITS.maxPairs : LANE_LIMITS.maxBands), {
    path: ['bands'],
    message: 'Trop de branches pour ce mode de répartition.',
  });
export const BeatBpm = z.number().min(1).max(600);
export const BeatCue = z.strictObject({
  level: z.number().int().min(-90).max(0),
  meter: z.number().int().positive().max(64),
  accent: z.number().int().min(0).max(90),
});
export const LaneTone = z.strictObject({
  frequency: z.number().min(20).max(20000),
  replace: z.boolean(),
  fade: z.boolean(),
  emitting: z.boolean(),
});
export const defaultLaneTone = () => ({ frequency: 1000, replace: false, fade: false, emitting: false });

export const LaneClip = z.strictObject({
  thresholdDb: z.number().min(-80).max(0),
  soft: z.boolean(),
  startPct: z.number().min(0).max(100),
  oversample: z.boolean(),
});
// Lecteur de fichier : lecture en continu depuis le disque (VDiskIn), rééchantillonnée si la fréquence du fichier
// diffère de celle du serveur. Formats lus par libsndfile côté scsynth ; le MP3 n'est pas proposé.
export const LANE_FILE_EXTENSIONS = ['.wav', '.wave', '.aif', '.aiff', '.flac'];
export const LaneFile = z.strictObject({
  // Chemin absolu sur la machine du moteur ; vide tant qu'aucun fichier n'est choisi.
  path: z
    .string()
    .refine(
      (p) => p === '' || LANE_FILE_EXTENSIONS.some((ext) => p.toLowerCase().endsWith(ext)),
      'Fichier WAV, AIFF ou FLAC attendu.',
    ),
  playing: z.boolean(),
  loop: z.boolean(),
  replace: z.boolean(),
  levelDb: z.number().min(-60).max(12),
});
export const defaultLaneFile = () => ({ path: '', playing: false, loop: true, replace: false, levelDb: 0 });

// Enregistreur de fichier : copie le signal du couloir à cet endroit dans un fichier WAV (DiskOut), sans le
// modifier. L'enregistrement en cours est un état du moteur (démarrer, arrêter), pas un réglage de la session.
export const LANE_RECORD_SAMPLE_FORMATS = ['int16', 'int24', 'float'];
export const LaneRecord = z.strictObject({ sampleFormat: z.enum(LANE_RECORD_SAMPLE_FORMATS) });
export const defaultLaneRecord = () => ({ sampleFormat: 'int24' });

export const defaultLaneClip = () => ({ thresholdDb: 0, soft: false, startPct: 80, oversample: false });

export const LaneChannels = z.strictObject({
  first: channel.max(MAX_CHANNELS),
  width: z.union([z.literal(1), z.literal(2)]),
});
// Formule qui dépend du nombre de voies (moyenne, déphasage réparti) : ~mxChannelRoute lui fournit toujours la
// largeur complète du bus, voies non sélectionnées à zéro. Elle s'applique donc à toutes les voies du couloir.
export const countsChannels = (step) => /\.\s*(?:size|mean)\b/.test(step.variant?.formula ?? '');
export function canRouteChannels(lane, step) {
  return (
    !countsChannels(step) &&
    step.type === 'processing' &&
    step.scope !== 'output' &&
    (step.custom || lane.kind === 'source') &&
    ['smoothing', 'inputCompressor', 'hp', 'lp', 'pitch', 'eq', 'bandCompressor', 'laneClip'].includes(step.stage)
  );
}
/** Composition du schéma des couloirs à partir du contrat des instantanés de variante. */
export function processingLaneStepSchema(variantSnapshot) {
  return z.strictObject({
    ...base,
    type: z.literal('processing'),
    channels: LaneChannels.optional(),
    inputFold: pairGain.optional(),
    stage: id,
    model: id,
    variantId: id.optional(),
    settings: z.record(z.string(), z.json()),
    custom: z.literal(true).optional(),
    scope: z.enum(['output', 'source']).optional(),
    variant: variantSnapshot.optional(),
  });
}

export const defaultWetPct = 100;
export const wetPct = z.number().min(0).max(100);
export const sumStep = z.strictObject({ ...base, type: z.literal('sum'), splitterId: id });

export function laneStepSchema(variantSnapshot) {
  return z.discriminatedUnion('type', [
    processingLaneStepSchema(variantSnapshot),
    z.strictObject({
      ...base,
      type: z.literal('vst3'),
      // Premier canal de la source envoyé à l'effet (1 par défaut) ; les autres canaux passent tels quels.
      firstChannel: z.number().int().min(1).max(MAX_CHANNELS).optional(),
      plugin: z.strictObject({
        classId: id,
        path: id,
        name: id,
        state: z.base64().optional(),
        parameters: z.array(z.number().min(0).max(1)).optional(),
      }),
    }),
    splitterStep,
    sumStep,
    z
      .strictObject({
        ...base,
        type: z.literal('selector'),
        pointB: id,
        selectedB: z.boolean().default(false),
        wetPct: wetPct.optional(),
      })
      .refine((s) => s.wetPct === undefined || !s.selectedB, 'Wet/Dry ne commute pas les points A/B.'),
  ]);
}

export function laneFields(step) {
  return {
    id,
    name: id,
    revision: z.number().int().min(1),
    steps: z.array(step),
    solo: z.boolean().optional(),
    mute: z.boolean().optional(),
  };
}

export function bandLaneSchema(step) {
  return z.strictObject({
    ...laneFields(step),
    kind: z.literal('band'),
    splitterId: id,
    destinations: z.tuple([]),
    levelDb: z.number().min(LANE_LIMITS.minBandLevelDb).max(LANE_LIMITS.maxBandLevelDb).optional(),
  });
}

export function busLaneSchema(step) {
  return z.strictObject({
    ...laneFields(step),
    kind: z.literal('bus'),
    width: channel,
    destinations: z.array(LaneDestination),
  });
}

export function lanesSchema(variantSnapshot) {
  const LaneStep = laneStepSchema(variantSnapshot);
  const common = { ...laneFields(LaneStep), destinations: z.array(LaneDestination) };
  const Lane = z.discriminatedUnion('kind', [
    z.strictObject({ ...common, kind: z.literal('source'), sourceId: id, sidechainSourceId: id.optional() }),
    busLaneSchema(LaneStep),
    z.strictObject({ ...common, kind: z.literal('output'), outputId: z.enum(['master', 'cue']) }),
    bandLaneSchema(LaneStep),
  ]);
  return z.array(Lane).superRefine(validateLanes);
}

/** Couloir dont les étapes contiennent le répartiteur `splitterId`. */
export function splitterOwner(lanes, splitterId) {
  return lanes.find((l) => l.steps.some((s) => s.id === splitterId && s.type === 'splitter'));
}
/** Couloir de source, de bus ou de sortie qui porte le programme d'un couloir de bande. */
export function rootLane(lanes, lane) {
  for (let i = 0; lane?.kind === 'band' && i <= LANE_LIMITS.maxDepth; i++) lane = splitterOwner(lanes, lane.splitterId);
  return lane?.kind === 'band' ? undefined : lane;
}
/** Largeur utile après Entrée. Un découpage fréquentiel conserve les canaux du signal. */
export function routedWidth(session, lane) {
  const root = rootLane(session.lanes, lane);
  if (root?.kind !== 'source') return root?.width ?? 2;
  if (root.steps[0]?.inputFold || root.steps[1]?.mode === 'pairs') return 2;
  return session.sources.find((s) => s.id === root.sourceId)?.width ?? 2;
}
/** Niveau de découpage : 0 pour un couloir ordinaire, 1 pour une bande, 2 pour une bande de bande. */
export function laneDepth(lanes, lane) {
  let depth = 0;
  for (; lane?.kind === 'band' && depth <= LANE_LIMITS.maxDepth; depth++) lane = splitterOwner(lanes, lane.splitterId);
  return depth;
}
/** Intervalle de fréquences d'un couloir : celui de sa bande, ou tout le spectre. */
export function laneRange(lanes, lane, nyquist) {
  const band =
    lane.kind === 'band' &&
    splitterOwner(lanes, lane.splitterId)
      ?.steps.find((s) => s.id === lane.splitterId)
      .bands.find((b) => b.laneId === lane.id);
  return [band?.fromHz ?? 0, Math.min(band?.toHz ?? nyquist, nyquist)];
}
/** Couloirs de bande d'un répartiteur, dans l'ordre des fréquences. */
export function bandLanes(lanes, splitterStep) {
  return splitterStep.bands.map((b) => lanes.find((l) => l.id === b.laneId));
}

/** Entrée du rendu. Une branche reçoit le signal de son parent au répartiteur,
 * tandis qu'une somme reçoit toutes les branches. Ne jamais choisir un fichier au hasard. */
export function laneRenderInput(session, lane, stepId) {
  const { lanes } = session;
  const root = rootLane(lanes, lane);
  if (!root) return null;
  const source = session.sources.find((s) => s.id === root.sourceId);
  const readers = [];
  function collect(current, stop) {
    for (const step of current.steps) {
      if (step.id === stop) break;
      if (step.bypass) continue;
      if (step.stage === 'laneFile' && step.settings.path) readers.push(step);
      if (step.type === 'splitter') for (const band of bandLanes(lanes, step)) collect(band);
    }
  }
  collect(lane, stepId);
  while (lane.kind === 'band') {
    const owner = splitterOwner(lanes, lane.splitterId);
    if (owner.steps.find((s) => s.id === lane.splitterId).bypass) return null;
    collect(owner, lane.splitterId);
    lane = owner;
  }
  if (readers.length > 1) return null;
  const reader = readers[0];
  const path = reader?.settings.path ?? source?.file?.path;
  if (!path) return null;
  return {
    root,
    owner: root.sourceId ?? root.outputId ?? root.id,
    width: source?.width ?? root.width ?? 2,
    readerId: reader?.id,
    path,
  };
}

export function reaches(lanes, id, target, seen = new Set()) {
  if (id === target) return true;
  if (seen.has(id)) return false;
  seen.add(id);
  return lanes
    .find((l) => l.id === id)
    ?.destinations.some((d) => d.kind === 'lane' && reaches(lanes, d.laneId, target, seen));
}
export function routingIssue(lanes, lane, rows, sourceWidth) {
  if (lane.kind === 'host')
    return rows.length ? ['VALIDATION', 'Le couloir hôte sort par son bus principal.'] : undefined;
  if (lane.kind === 'band') return rows.length ? ['VALIDATION', 'Une bande ne sort que par son sommateur.'] : undefined;
  if (lane.kind === 'exit') return rows.length ? ['VALIDATION', 'Un port de sortie termine le circuit.'] : undefined;
  if (lane.kind === 'output' && !rows.length) return ['NO_DESTINATION', 'Conserver au moins une sortie physique.'];
  const used = new Set();
  for (const row of rows) {
    const key = row.laneId ?? row.firstChannel;
    if (used.has(key) || !Number.isFinite(Math.fround(10 ** ((row.levelDb ?? 0) / 20))))
      return ['VALIDATION', 'Choisir des destinations distinctes et un gain représentable.'];
    used.add(key);
    if (lane.kind === 'output' && row.kind === 'physical') continue;
    const target = lanes.find((l) => l.id === row.laneId);
    if (
      lane.kind === 'output' ||
      lane.kind === 'band' ||
      row.kind !== 'lane' ||
      !target ||
      target.kind === 'source' ||
      target.kind === 'entry' ||
      target.kind === 'band' ||
      target.kind === 'host'
    )
      return ['VALIDATION', 'Destination incompatible.'];
    if (reaches(lanes, target.id, lane.id)) return ['CYCLE', 'Créerait une boucle.'];
    if (lane.kind === 'bus' || target.kind === 'bus' || lane.kind === 'entry' || target.kind === 'exit') {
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

export function validateLanes(lanes, ctx) {
  const identities = new Set(),
    owners = new Set(),
    claimed = new Map();
  function unique(value, path) {
    if (identities.has(value))
      ctx.addIssue({ code: 'custom', path, message: 'Identifiant de couloir ou d’étape dupliqué.' });
    identities.add(value);
  }
  function visitChain(lane, i) {
    const steps = lane.steps,
      path = [i, 'steps'];
    let pending;
    for (const [j, step] of steps.entries()) {
      unique(step.id, [...path, j, 'id']);
      if (step.inputFold && (lane.kind !== 'source' || step.stage !== 'input' || step.custom))
        ctx.addIssue({ code: 'custom', path: [...path, j], message: 'Somme réservée à l’entrée source.' });
      if (step.channels && !canRouteChannels(lane, step))
        ctx.addIssue({ code: 'custom', path: [...path, j], message: 'Affectation de canaux impossible.' });
      if (
        step.stage === 'laneTone' &&
        (!step.custom ||
          step.scope === 'output' ||
          step.variant ||
          step.variantId ||
          !LaneTone.safeParse(step.settings).success)
      )
        ctx.addIssue({ code: 'custom', path: [...path, j], message: 'Signal de test invalide.' });
      if (
        step.stage === 'laneClip' &&
        (!step.custom ||
          step.scope === 'output' ||
          step.variant ||
          step.variantId ||
          !LaneClip.safeParse({ startPct: 0, ...step.settings }).success)
      )
        ctx.addIssue({ code: 'custom', path: [...path, j], message: 'Écrêteur de couloir invalide.' });
      if (
        step.stage === 'laneFile' &&
        (!step.custom ||
          step.scope === 'output' ||
          step.variant ||
          step.variantId ||
          !LaneFile.safeParse(step.settings).success)
      )
        ctx.addIssue({ code: 'custom', path: [...path, j], message: 'Lecteur de fichier invalide.' });
      if (
        step.stage === 'laneRecord' &&
        (!step.custom ||
          step.scope === 'output' ||
          step.variant ||
          step.variantId ||
          !LaneRecord.safeParse(step.settings).success)
      )
        ctx.addIssue({ code: 'custom', path: [...path, j], message: 'Enregistreur de fichier invalide.' });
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
      if (step.type === 'splitter') {
        if (laneDepth(lanes, lane) >= LANE_LIMITS.maxDepth)
          ctx.addIssue({ code: 'custom', path: [...path, j], message: 'Deux niveaux de découpage au maximum.' });
        const pairs = step.mode === 'pairs';
        if (
          pairs !== !!step.pairGain ||
          (pairs &&
            (lane.kind !== 'source' || j !== 1 || steps[0]?.stage !== 'input' || steps[0].inputFold || step.bypass))
        )
          ctx.addIssue({
            code: 'custom',
            path: [...path, j],
            message: 'Le séparateur de voies doit rester actif juste après Entrée.',
          });
        const copy = pairs || step.mode === 'copy';
        step.bands.forEach((b, k) => {
          const at = [...path, j, 'bands', k];
          if (b.fromHz >= b.toHz) ctx.addIssue({ code: 'custom', path: at, message: 'Intervalle de bande invalide.' });
          if (copy && (b.fromHz !== step.bands[0].fromHz || b.toHz !== step.bands[0].toHz))
            ctx.addIssue({
              code: 'custom',
              path: at,
              message: 'Les branches d’une copie couvrent le même intervalle.',
            });
          if (!copy && k && b.fromHz !== step.bands[k - 1].toHz)
            ctx.addIssue({ code: 'custom', path: at, message: 'Les bandes doivent être contiguës.' });
          const band = lanes.find((l) => l.id === b.laneId);
          if (band?.kind !== 'band' || band.splitterId !== step.id || claimed.has(b.laneId))
            ctx.addIssue({ code: 'custom', path: at, message: 'Couloir de bande introuvable ou partagé.' });
          claimed.set(b.laneId, step.id);
        });
      }
      pending = step.type === 'splitter' ? step.id : undefined;
    }
    if (pending) ctx.addIssue({ code: 'custom', path, message: 'Somme manquante après le répartiteur.' });
  }
  lanes.forEach((lane, i) => {
    unique(lane.id, [i, 'id']);
    if (lane.kind === 'source' || lane.kind === 'output') {
      const owner = lane.kind + ':' + (lane.sourceId ?? lane.outputId);
      if (owners.has(owner))
        ctx.addIssue({ code: 'custom', path: [i], message: 'Couloir de source ou de sortie dupliqué.' });
      owners.add(owner);
    }
    if (lane.sidechainSourceId) {
      const visited = new Set([lane.sourceId]);
      let next = lane.sidechainSourceId;
      while (next) {
        const source = lanes.find((l) => l.kind === 'source' && l.sourceId === next);
        if (!source || visited.has(next)) {
          ctx.addIssue({
            code: 'custom',
            path: [i, 'sidechainSourceId'],
            message: 'Commande externe absente ou circulaire.',
          });
          break;
        }
        visited.add(next);
        next = source.sidechainSourceId;
      }
    }
    visitChain(lane, i);
    const issue = routingIssue(lanes, lane, lane.destinations);
    if (issue) ctx.addIssue({ code: 'custom', path: [i, 'destinations'], message: issue[1] });
  });
  lanes.forEach((lane, i) => {
    if (lane.kind === 'band' && claimed.get(lane.id) !== lane.splitterId)
      ctx.addIssue({ code: 'custom', path: [i, 'splitterId'], message: 'Bande sans répartiteur.' });
  });
}

/**
 * Point de mesure du spectre (colonne Spectre posée sur un lien) : « couloir » mesure la fin du couloir,
 * avant ses envois ; « couloir@étape » mesure le signal juste après cette étape. La mesure n'a aucun effet
 * sur le son : un nœud lit le bus, sans l'écrire.
 */
export function parseSpectrumPoint(point) {
  const range = /#([1-9]\d{0,2}):([12])$/.exec(point);
  const base = range ? point.slice(0, range.index) : point;
  const at = base.indexOf('@');
  const result = at < 0 ? { laneId: base, after: null } : { laneId: base.slice(0, at), after: base.slice(at + 1) };
  if (range) result.channels = { first: Number(range[1]), width: Number(range[2]) };
  return result;
}

/** Raison pour laquelle un point ne peut pas être mesuré dans `lanes`, ou null s'il est valide. */
export function spectrumPointProblem(lanes, point, sources = []) {
  const { laneId, after, channels } = parseSpectrumPoint(point);
  const lane = lanes.find((l) => l.id === laneId);
  if (!lane) return `Couloir inconnu : ${laneId}.`;
  if (channels) {
    const root = rootLane(lanes, lane);
    const width = root?.kind === 'source' ? sources.find((s) => s.id === root.sourceId)?.width : (root?.width ?? 2);
    if (!width || channels.first + channels.width - 1 > width) return 'Canaux de mesure hors du couloir.';
  }
  if (after === null || after === 'entry') return null;
  const step = lane.steps.find((s) => s.id === after);
  if (!step) return `Étape inconnue dans ce couloir : ${after}.`;
  // Après un répartiteur, le signal est dans plusieurs bandes : la mesure se pose dans une bande.
  if (step.type === 'splitter') return 'Poser la mesure dans une bande, après le répartiteur.';
  if (step.type === 'processing' && !step.custom && step.settings?.inserted === false)
    return 'Étape absente du moteur : l’insérer avant de la mesurer.';
  return null;
}
