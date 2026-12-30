import { ApiError } from '../contract/errors.js';
import { isDeepStrictEqual } from 'node:util';
import { laneRenderInput, routedWidth, rootLane, splitterOwner } from '../contract/lanes.js';
import { SOURCE_GRAPH_ORDER, OUTPUT_GRAPH_ORDER } from '../contract/chains.js';
import { defaultSourceProcessing, defaultOutput, SourceProcessing, Output } from '../contract/schemas.js';

/*
 * Les couloirs (`session.lanes`) sont la seule source de vérité des traitements. Les vues historiques
 * `sources[].processing`, `sources[].variants` et `outputs` sont dérivées des étapes fixes des couloirs
 * par `materialize` : elles servent aux commandes SuperCollider et à l'API, ne sont jamais enregistrées
 * et ne doivent pas être modifiées directement. Pour changer un réglage, modifier l'étape du couloir
 * (voir `setFixedStage`), puis appeler `materialize`.
 */

const OUTPUTS = ['master', 'cue'];

export function moveTargets(lane, step) {
  if (step.type !== 'processing' || (lane.kind === 'source' && ['input', 'mix'].includes(step.stage))) return [];
  const remaining = lane.steps.filter((s) => s !== step);
  const anchors = remaining
    .filter(
      (s) =>
        !(s.stage === 'input' && remaining[1]?.mode === 'pairs') &&
        s.type !== 'splitter' &&
        (s.stage !== 'mix' || lane.kind === 'output') &&
        s.settings?.inserted !== false,
    )
    .map((s) => s.id);
  if (lane.kind === 'output') anchors.unshift(null);
  return anchors.filter((id) => {
    const index = remaining.findIndex((s) => s.id === id);
    const order = [...remaining.slice(0, index + 1), step, ...remaining.slice(index + 1)];
    return order.every(
      (s, j) => s.type !== 'selector' || s.pointB === 'entry' || order.slice(0, j).some((p) => p.id === s.pointB),
    );
  });
}

export function reorderLane(current, lane, step, after) {
  const next = structuredClone(current);
  const steps = next.lanes.find((row) => row.id === lane.id).steps;
  const [moved] = steps.splice(
    steps.findIndex((s) => s.id === step.id),
    1,
  );
  steps.splice(steps.findIndex((s) => s.id === after) + 1, 0, moved);
  return materialize(next, current);
}

/** Ordre des étages fixes d'un couloir de source ou de sortie. */
export function fixedOrder(scope) {
  return scope === 'source' ? SOURCE_GRAPH_ORDER : OUTPUT_GRAPH_ORDER;
}

/** Couloir d'une source ou d'une sortie ; `null` si absent. */
export function ownerLane(session, scope, id) {
  return session.lanes.find((l) => (scope === 'source' ? l.sourceId === id : l.outputId === id)) ?? null;
}

/** Première étape fixe (non copiée par l'utilisateur) d'un étage dans un couloir. */
export function fixedStep(lane, stage) {
  return lane.steps.find((s) => s.type === 'processing' && !s.custom && s.stage === stage) ?? null;
}

const gainOf = (destination) =>
  !destination || destination.mute ? 0 : Number((10 ** ((destination.levelDb ?? 0) / 20)).toPrecision(12));

function cueDestination(lane, cueLaneId) {
  return lane.destinations.find((d) => d.kind === 'lane' && d.laneId === cueLaneId) ?? null;
}

/** Destination Cue d'un départ de `gain` linéaire (0 : coupé). */
export function cueSend(laneId, gain) {
  return { kind: 'lane', laneId, levelDb: gain > 0 ? 20 * Math.log10(gain) : 0, mute: gain === 0 };
}

/**
 * Remplace les réglages de l'étage fixe `stage` du couloir de `scope`/`id` dans `session` (modifiée sur place).
 * Le départ Cue d'une source n'existe que comme destination du couloir : `mix.cue` est converti en niveau.
 * `variant` : `undefined` conserve la variante, `null` la retire, un instantané la remplace.
 */
export function setFixedStage(session, scope, id, stage, settings, variant) {
  const lane = ownerLane(session, scope, id);
  const step = lane && fixedStep(lane, stage);
  if (!step) throw new Error(`Étape fixe ${stage} absente du couloir de ${id}.`);
  const value = structuredClone(settings);
  if (scope === 'source' && stage === 'mix' && 'cue' in value) {
    const cueLane = ownerLane(session, 'output', 'cue');
    const gain = value.cue;
    delete value.cue;
    const current = cueDestination(lane, cueLane.id);
    if (gainOf(current) !== gain) {
      const send = cueSend(cueLane.id, gain);
      if (current) Object.assign(current, { levelDb: send.levelDb, mute: send.mute });
      else lane.destinations.push(send);
    }
  }
  step.settings = value;
  if (variant === null) {
    delete step.variant;
    delete step.variantId;
  } else if (variant !== undefined) {
    step.variant = structuredClone(variant);
  }
}

function fixedView(session, lane, scope) {
  const defaults = scope === 'source' ? defaultSourceProcessing() : defaultOutput();
  const settings = {};
  const variants = {};
  // Ordre des champs du schéma de l'étage, pour que les vues gardent la forme publiée par l'API.
  for (const stage of Object.keys((scope === 'source' ? SourceProcessing : Output).shape)) {
    const step = lane && fixedStep(lane, stage);
    settings[stage] = structuredClone(step?.settings ?? defaults[stage]);
    if (step?.variant) variants[stage] = structuredClone(step.variant);
  }
  if (scope === 'source') {
    const cueLane = ownerLane(session, 'output', 'cue');
    const { volume, ...rest } = settings.mix;
    settings.mix = { volume, cue: gainOf(lane && cueLane && cueDestination(lane, cueLane.id)), ...rest };
  }
  return { settings, variants };
}

function deriveFixedStep(step, stage, scope, view) {
  const settings = view.settings[stage];
  const bypass =
    settings.inserted === false ||
    settings.enabled === false ||
    settings.bypass === true ||
    (stage === 'bandCompressor' && ['low', 'mid', 'high'].every((b) => settings[b].bypass)) ||
    (stage === 'pitch' && settings.blend === -1 && settings.level === 1);
  const { variant, variantId, ...rest } = step;
  return {
    ...rest,
    model: variant?.model ?? settings.model ?? (stage === 'limiter' ? 'Limiter' : stage),
    ...(variant && { variantId: variant.id, variant }),
    bypass: !!bypass,
  };
}

function newFixedSteps(laneId, scope, settings, variants = {}) {
  return fixedOrder(scope).map((stage) => {
    const value = structuredClone(settings[stage]);
    if (scope === 'source' && stage === 'mix') delete value.cue;
    return {
      id: `step-${laneId}-${stage}`,
      type: 'processing',
      stage,
      model: stage,
      bypass: false,
      settings: value,
      ...(variants[stage] && { variant: structuredClone(variants[stage]) }),
    };
  });
}

/** Couloir d'une nouvelle source : étages fixes par défaut, départs Master et Cue. */
export function newSourceLane(session, source, processing = defaultSourceProcessing(), variants = {}) {
  const id = 'lane-' + source.id;
  const master = ownerLane(session, 'output', 'master');
  const cue = ownerLane(session, 'output', 'cue');
  return {
    id,
    kind: 'source',
    sourceId: source.id,
    name: source.name || source.id,
    revision: 1,
    steps: newFixedSteps(id, 'source', processing, variants),
    destinations: [{ kind: 'lane', laneId: master.id, levelDb: 0, mute: false }, cueSend(cue.id, processing.mix.cue)],
  };
}

/** Couloir de sortie Master ou Cue avec ses étages par défaut. */
export function newOutputLane(output, firstChannel, settings = defaultOutput(), variants = {}) {
  const id = 'lane-' + output;
  return {
    id,
    kind: 'output',
    outputId: output,
    name: output === 'master' ? 'Master' : 'Cue',
    revision: 1,
    steps: newFixedSteps(id, 'output', settings, variants),
    destinations: [{ kind: 'physical', firstChannel, width: 2 }],
  };
}

export function inputPairs(session, lane) {
  const source = session.sources.find((s) => s.id === lane.sourceId);
  if (source && !source.file && source.inputs?.length > 1 && source.inputs.every((p) => p.width === 2))
    return source.inputs.map((p) => p.first);
}

// Même delta de révisions pour un circuit enregistré ou une session audio confirmée.
export function* laneChanges(previous, session) {
  const removed = new Map(previous.lanes.map((lane) => [lane.id, lane.revision]));
  for (const lane of session.lanes) {
    if (removed.get(lane.id) !== lane.revision) yield { laneId: lane.id, revision: lane.revision, lane };
    removed.delete(lane.id);
  }
  for (const [laneId, revision] of removed) yield { laneId, revision: revision + 1 };
}

function versionLane(lane, previous, original) {
  const { revision, ...content } = lane;
  // Couloir non confirmé (création) : sa révision est conservée telle quelle.
  if (!previous || previous === original) return { ...content, revision: revision ?? 1 };
  const { revision: before, ...old } = previous;
  return { ...content, revision: isDeepStrictEqual(old, content) ? before : Math.max(before + 1, revision ?? 1) };
}

/** Numéro d'une bande dans son répartiteur, préfixé par celui de la bande parente (« 2.1 »). */
function bandLabel(lanes, lane) {
  const owner = splitterOwner(lanes, lane.splitterId);
  const index = owner.steps.find((s) => s.id === lane.splitterId).bands.findIndex((b) => b.laneId === lane.id);
  return (owner.kind === 'band' ? bandLabel(lanes, owner) + '.' : '') + (index + 1);
}

/**
 * Recalcule à partir des couloirs les champs dérivés des étapes fixes (modèle, contournement), le nom des
 * couloirs de source, la sortie physique principale des couloirs de sortie, les révisions (par rapport à
 * l'état confirmé `previous`) et les vues `sources[].processing`, `sources[].variants` et `outputs`.
 */
export function materialize(session, previous = session) {
  const originals = previous.lanes ?? [];
  const circuit = session.lanes.some((l) => l.kind === 'entry');
  const views = new Map();
  const rank = (lane) =>
    lane.kind === 'band'
      ? rank(rootLane(session.lanes, lane))
      : lane.kind === 'source'
        ? session.sources.findIndex((s) => s.id === lane.sourceId)
        : lane.kind === 'bus'
          ? session.sources.length
          : session.sources.length + 1 + OUTPUTS.indexOf(lane.outputId);
  // Les bandes d'un couloir retiré (source supprimée) disparaissent avec lui.
  let kept = session.lanes.filter((l) => l.kind !== 'source' || session.sources.some((s) => s.id === l.sourceId));
  for (let size = -1; size !== kept.length;) {
    size = kept.length;
    kept = kept.filter((l) => l.kind !== 'band' || splitterOwner(kept, l.splitterId));
  }
  if (circuit)
    return {
      ...session,
      lanes: kept.map((lane) => {
        const next = structuredClone(lane);
        if (next.kind === 'band' && !['Sec', 'Traité'].includes(next.name))
          next.name = 'Bande ' + bandLabel(kept, next);
        return versionLane(
          next,
          originals.find((l) => l.id === lane.id),
          lane,
        );
      }),
    };
  const ordered = kept
    .map((lane, index) => ({ lane, index }))
    .sort((a, b) => rank(a.lane) - rank(b.lane) || a.index - b.index)
    .map(({ lane }) => lane);
  const lanes = ordered.map((lane) => {
    let next = structuredClone(lane);
    if (next.kind === 'band') next.name = 'Bande ' + bandLabel(kept, next);
    if (next.kind === 'source') {
      const source = session.sources.find((s) => s.id === next.sourceId);
      const split = next.steps.find((s) => s.mode === 'pairs');
      if (split || next.steps[0]?.inputFold) {
        if (
          source.file ||
          !(source.inputs?.length >= 2) ||
          source.inputs.some((p) => p.width !== 2) ||
          (split && split.bands.length !== source.inputs.length)
        )
          throw new ApiError(
            'VALIDATION',
            400,
            'Rétablissez les canaux indépendants dans Entrée avant de modifier le nombre de paires.',
          );
      }
      next.name = source.name || source.id;
    }
    const before = originals.find((l) => l.id === lane.id);
    // Garder les anciennes sélections hors paire éditables, sans les étendre au bus entier.
    if (next.steps.some((s) => s.channels)) {
      const width = routedWidth({ ...session, lanes: kept }, next);
      for (const step of next.steps)
        if (
          step.channels &&
          step.channels.first + step.channels.width - 1 > width &&
          before &&
          routedWidth(previous, before) > width
        )
          throw new ApiError(
            'VALIDATION',
            400,
            `${next.name} · ${step.stage} : sélection hors des ${width} canaux routés. Modifiez les canaux du traitement avant de changer le routage.`,
          );
    }
    if (next.kind === 'output') {
      const firstChannel = session.outputChannels[next.outputId];
      const [main, ...rest] = next.destinations;
      next.destinations = [
        { ...main, kind: 'physical', firstChannel, width: 2 },
        ...rest.filter((d) => d.firstChannel !== firstChannel),
      ];
    }
    if (next.kind === 'source' || next.kind === 'output') {
      const scope = next.kind;
      const view = fixedView(session, next, scope);
      views.set(next.id, view);
      next.steps = next.steps.map((step) =>
        step.type === 'processing' && !step.custom && fixedStep(next, step.stage) === step
          ? deriveFixedStep(step, step.stage, scope, view)
          : step,
      );
    }

    const result = versionLane(next, before, lane);
    // La carte expose les prises et le chemin de la source fichier, même à étapes identiques.
    if (
      next.kind === 'source' &&
      previous !== session &&
      before?.revision === result.revision &&
      (!isDeepStrictEqual(inputPairs(previous, before), inputPairs(session, next)) ||
        previous.sources.find((s) => s.id === before.sourceId)?.file?.path !==
          session.sources.find((s) => s.id === next.sourceId)?.file?.path)
    )
      result.revision++;
    // Le lecteur peut être dans un autre couloir. L’inspecteur ignore les
    // notifications dont la révision est déjà connue.
    if (previous !== session && before?.revision === result.revision) {
      for (const step of result.steps) {
        if (step.stage !== 'laneRecord') continue;
        const oldInput = laneRenderInput(previous, before, step.id);
        const input = laneRenderInput(session, result, step.id);
        if (!!input !== !!oldInput || input?.readerId !== oldInput?.readerId) {
          result.revision++;
          break;
        }
      }
    }
    return result;
  });
  const viewOf = (scope, id) => views.get(lanes.find((l) => (scope === 'source' ? l.sourceId : l.outputId) === id)?.id);
  const sources = session.sources.map((source) => {
    const { processing, variants, id, name, ...identity } = source;
    const view = viewOf('source', id);
    return {
      id,
      ...(name !== undefined && { name }),
      processing: view.settings,
      ...(Object.keys(view.variants).length && { variants: view.variants }),
      ...identity,
    };
  });
  const outputs = Object.fromEntries(
    OUTPUTS.map((output) => {
      const view = viewOf('output', output);
      return [output, { ...view.settings, ...(Object.keys(view.variants).length && { variants: view.variants }) }];
    }),
  );
  return { ...session, sources, outputs, lanes };
}

/** Ne jamais relancer une émission de test ni une lecture de fichier au chargement ou au redémarrage. */
export function silentLanes(lanes) {
  if (!Array.isArray(lanes)) return lanes;
  return lanes.map((lane) => ({
    ...lane,
    steps: lane.steps?.map((step) =>
      step.stage === 'laneTone' && step.settings.emitting
        ? { ...step, settings: { ...step.settings, emitting: false } }
        : step.stage === 'laneFile' && step.settings.playing
          ? { ...step, settings: { ...step.settings, playing: false } }
          : step,
    ),
  }));
}

/** Une source fichier ne reprend jamais sa lecture d'elle-même (chargement, preset, redémarrage). */
export function silentSources(sources) {
  if (!Array.isArray(sources)) return sources;
  return sources.map((source) =>
    source.file?.playing ? { ...source, file: { ...source.file, playing: false } } : source,
  );
}

/** Session enregistrable sans les vues dérivées. */
export function storedSession(session) {
  return {
    version: 5,
    nextSourceSeq: session.nextSourceSeq,
    sources: silentSources(session.sources).map(({ processing, variants, ...identity }) => structuredClone(identity)),
    outputChannels: { ...session.outputChannels },
    outputDestinations: { master: null, cue: null, ...session.outputDestinations },
    lanes: structuredClone(silentLanes(session.lanes)),
  };
}
