import {
  Session,
  SourceCreate,
  SOURCE_FILE_WIDTHS,
  SourcePatch,
  Source,
  SourceIdentity,
  SourceProcessing,
  CompBand,
  Crossover,
  Output,
  OutputDestinations,
  SOURCE_STAGES,
  OUTPUT_STAGES,
  BAND_GROUPS,
  defaultSourceProcessing,
  defaultOutput,
} from '../contract/schemas.js';
import { z } from 'zod';
import { ApiError, codes } from '../contract/errors.js';
import { SOURCE_GRAPH_ORDER, OUTPUT_GRAPH_ORDER } from '../contract/chains.js';
import { assignInputs, contiguousInputs, migrateSourceInputs, checkSourceInputs } from './source-inputs.js';
import { checkLaneFile } from './lane-steps.js';

import { fixedStep, materialize, newOutputLane, newSourceLane, ownerLane, setFixedStage } from './session-lanes.js';

const fail = (code, message) => new ApiError(code, codes[code], message);

/** Validation stricte d'un corps ou d'un contenu : 400 VALIDATION avec le détail des écarts. */
export function parse(schema, value, what) {
  const r = schema.safeParse(value);
  if (!r.success) {
    const detail = r.error.issues.map((i) => `${i.path.join('.') || '(racine)'} : ${i.message}`).join(' ; ');
    throw fail('VALIDATION', `${what} invalide (${detail})`);
  }
  return r.data;
}

const clone = (v) => structuredClone(v);

/** Normalise les entrées des sources avant validation stricte. */
export function migrateLegacyOutputFields(value) {
  if (value === null || typeof value !== 'object') return value;
  const next = clone(value);
  const content = next.content ?? next;
  if (Array.isArray(content.sources)) content.sources = content.sources.map(migrateSourceInputs);
  return next;
}

export function emptySession() {
  return materialize({
    version: 5,
    nextSourceSeq: 1,
    sources: [],
    outputChannels: { master: 1, cue: 3 },
    outputDestinations: { master: null, cue: null },
    lanes: [newOutputLane('master', 1), newOutputLane('cue', 3)],
  });
}

export { checkSourceInputs as validateChannels };

/**
 * Valide les réglages des étapes fixes de chaque couloir de source ou de sortie avec le schéma de leur étage
 * (valeurs par défaut complétées) et vérifie que chaque étage fixe est présent une fois. Modifie `lanes`.
 */
export function normalizeFixedSettings(lanes) {
  for (const lane of lanes) {
    for (const step of lane.steps) {
      if (step.stage === 'laneTone') step.settings.emitting = false;
      if (step.stage === 'laneFile') step.settings.playing = false;
      // Avant le réglage du début de saturation, le tanh agissait dès zéro.
      if (step.stage === 'laneClip') step.settings.startPct ??= 0;
    }
    if (lane.kind !== 'source' && lane.kind !== 'output') continue;
    const schema = lane.kind === 'source' ? SourceProcessing : Output;
    const fixed = lane.steps.filter((step) => step.type === 'processing' && !step.custom);
    const stages = fixed.map((step) => step.stage);
    const expected = lane.kind === 'source' ? SOURCE_GRAPH_ORDER : OUTPUT_GRAPH_ORDER;
    if (stages.length !== expected.length || expected.some((stage) => !stages.includes(stage)))
      throw fail('VALIDATION', `Étages fixes incomplets dans le couloir ${lane.id}.`);
    for (const step of fixed) {
      const mix = lane.kind === 'source' && step.stage === 'mix';
      const data = parse(
        schema.shape[step.stage],
        mix ? { ...step.settings, cue: 0 } : step.settings,
        `Couloir ${lane.id}, étape ${step.stage}`,
      );
      if (mix) delete data.cue;
      step.settings = data;
    }
  }
  return lanes;
}

/** Chaque source et chaque sortie a exactement un couloir. */
export function checkLaneOwners(sources, lanes) {
  for (const source of sources) {
    if (lanes.filter((l) => l.kind === 'source' && l.sourceId === source.id).length !== 1)
      throw fail('VALIDATION', `Un couloir et un seul attendu pour la source ${source.id}.`);
  }
  for (const output of ['master', 'cue']) {
    if (lanes.filter((l) => l.kind === 'output' && l.outputId === output).length !== 1)
      throw fail('VALIDATION', `Un couloir et un seul attendu pour la sortie ${output}.`);
  }
  if (lanes.some((l) => l.kind === 'source' && !sources.some((s) => s.id === l.sourceId)))
    throw fail('VALIDATION', 'Couloir de source sans source.');
}

function indexOfSource(session, id) {
  const i = session.sources.findIndex((s) => s.id === id);
  if (i < 0) throw fail('NOT_FOUND', `Source inconnue : ${id}.`);
  return i;
}

function checkOutput(output) {
  if (output !== 'master' && output !== 'cue') throw fail('NOT_FOUND', `Sortie inconnue : ${output}.`);
}

/** Variante compatible avec de nouveaux réglages : `null` (retirée) si l'étage est retiré ou change de modèle. */
function keptVariant(active, settings) {
  return active && (settings.inserted === false || (settings.model !== undefined && settings.model !== active.model))
    ? null
    : undefined;
}

/** Applique `edit(next)` à une copie de la session puis recalcule les vues. */
function edit(session, change) {
  const next = clone(session);
  change(next);
  return materialize(next, session);
}

export function addSource(session, input, capacity) {
  const data = parse(SourceCreate, input, 'Source');
  const identity = { id: 'src-' + session.nextSourceSeq, ...(data.name && { name: data.name }) };
  const source = data.file
    ? {
        ...identity,
        inputs: [],
        nextInputSeq: 1,
        width: data.width ?? 2,
        // La lecture démarre à la demande : une source fichier naît en pause.
        file: { path: data.file.path, playing: false, loop: data.file.loop ?? true },
      }
    : assignInputs(identity, data.inputs ?? contiguousInputs(data.firstChannel, data.width));
  if (source.file) checkLaneFile(source.file.path);
  checkSourceInputs([...session.sources, source], capacity);
  const next = edit(session, (draft) => {
    draft.sources.push(source);
    draft.nextSourceSeq = session.nextSourceSeq + 1;
    draft.lanes.push(newSourceLane(draft, source));
  });
  return { session: next, source: clone(next.sources.at(-1)) };
}

export function patchSource(session, id, patch, capacity) {
  const i = indexOfSource(session, id);
  const data = parse(SourcePatch, patch, 'Modification de source');
  if (Object.keys(data).length === 0) throw fail('VALIDATION', 'Modification de source vide.');
  const original = migrateSourceInputs(session.sources[i]);
  let source = clone(original);
  if (data.name !== undefined) {
    if (data.name) source.name = data.name;
    else delete source.name;
  }
  if (data.file || source.file) {
    if (!source.file) throw fail('VALIDATION', 'Cette source lit des entrées TimoxVasio, pas un fichier.');
    if (data.width !== undefined) {
      if (!SOURCE_FILE_WIDTHS.includes(data.width)) throw fail('VALIDATION', 'Une source fichier est mono ou stéréo.');
      source.width = data.width;
    }
    source.file = { ...source.file, ...data.file };
    if (data.file?.path !== undefined) {
      checkLaneFile(source.file.path);
      source.file.playing = false;
    }
  } else if (data.inputs) source = assignInputs(source, data.inputs);
  else if (data.firstChannel !== undefined || data.width !== undefined) {
    const entries = contiguousInputs(data.firstChannel ?? source.firstChannel, data.width ?? source.width).map(
      (input, index) => ({ ...source.inputs[index], ...input }),
    );
    source = assignInputs(source, entries);
  }
  const sources = session.sources.map((s, k) => (k === i ? source : s));
  checkSourceInputs(sources, capacity);
  return edit(session, (draft) => {
    draft.sources[i] = source;
  });
}

export function removeSource(session, id) {
  const i = indexOfSource(session, id);
  return edit(session, (draft) => {
    draft.sources.splice(i, 1);
    draft.lanes = draft.lanes.filter((l) => l.sourceId !== id);
    for (const lane of draft.lanes) if (lane.sidechainSourceId === id) delete lane.sidechainSourceId;
  });
}

function stageValue(current, value, partial) {
  if (!partial) return value;
  if (!value || typeof value !== 'object' || Array.isArray(value) || !Object.keys(value).length) {
    throw fail('VALIDATION', 'Indiquer au moins un champ de réglage dans un objet.');
  }
  return { ...current, ...value };
}

export function setSourceStage(session, id, stage, value, partial = false) {
  const i = indexOfSource(session, id);
  if (!SOURCE_STAGES.includes(stage)) throw fail('VALIDATION', `Étage de source inconnu : ${stage}.`);
  const source = session.sources[i];
  const data = parse(
    SourceProcessing.shape[stage],
    stageValue(source.processing[stage], value, partial),
    `Étage ${stage}`,
  );
  // Source fichier : la prise est le lecteur de fichier, qui ne lit ni mul ni add (réglages de SoundIn).
  const current = source.processing.input;
  if (source.file && stage === 'input' && (data.mul !== current.mul || data.add !== current.add))
    throw fail('VALIDATION', 'Une source fichier n’a pas de multiplicateur ni de décalage d’entrée : réglez le gain.');
  return edit(session, (draft) =>
    setFixedStage(draft, 'source', id, stage, data, keptVariant(source.variants?.[stage], data)),
  );
}

export function setSourceBand(session, id, band, value, partial = false) {
  const i = indexOfSource(session, id);
  if (!BAND_GROUPS.includes(band)) throw fail('VALIDATION', `Bande inconnue : ${band}.`);
  const current = session.sources[i].processing.bandCompressor;
  const data = parse(
    band === 'crossover' ? Crossover : CompBand,
    stageValue(current[band], value, partial),
    `Bande ${band}`,
  );
  return edit(session, (draft) => setFixedStage(draft, 'source', id, 'bandCompressor', { ...current, [band]: data }));
}

/** Étages d'une source qui peuvent être absents de scsynth (couloir vide : seuls l'entrée et le mix restent). */
export const OPTIONAL_SOURCE_STAGES = ['smoothing', 'inputCompressor', 'eq', 'hp', 'lp', 'pitch', 'bandCompressor'];

/** Insère (true) ou retire (false) un étage facultatif ; ses réglages restent mémorisés. */
export function setSourcePresence(session, id, stage, inserted) {
  const i = indexOfSource(session, id);
  if (!OPTIONAL_SOURCE_STAGES.includes(stage)) throw fail('VALIDATION', `Étage toujours présent : ${stage}.`);
  if (typeof inserted !== 'boolean') throw fail('VALIDATION', 'inserted doit être un booléen.');
  const current = session.sources[i].processing[stage];
  return edit(session, (draft) => setFixedStage(draft, 'source', id, stage, { ...current, inserted }));
}

/** Remise aux valeurs par défaut d'un étage de source (tout étage de SOURCE_STAGES) ; sa présence est conservée. */
export function resetSourceStage(session, id, stage) {
  const i = indexOfSource(session, id);
  if (!SOURCE_STAGES.includes(stage)) throw fail('VALIDATION', `Étage de source inconnu : ${stage}.`);
  const value = defaultSourceProcessing()[stage];
  const inserted = session.sources[i].processing[stage]?.inserted;
  if (inserted !== undefined && 'inserted' in value) value.inserted = inserted;
  return edit(session, (draft) => setFixedStage(draft, 'source', id, stage, value, null));
}

/** Remise aux valeurs par défaut d'une bande (ou de la répartition) du compresseur multibande. */
export function resetSourceBand(session, id, band) {
  const i = indexOfSource(session, id);
  if (!BAND_GROUPS.includes(band)) throw fail('VALIDATION', `Bande inconnue : ${band}.`);
  const current = session.sources[i].processing.bandCompressor;
  return edit(session, (draft) =>
    setFixedStage(draft, 'source', id, 'bandCompressor', {
      ...current,
      [band]: defaultSourceProcessing().bandCompressor[band],
    }),
  );
}

function resetFixedStages(draft, scope, id) {
  const defaults = scope === 'source' ? defaultSourceProcessing() : defaultOutput();
  for (const stage of Object.keys(defaults)) setFixedStage(draft, scope, id, stage, defaults[stage], null);
}

/** Remise aux valeurs par défaut de toute la chaîne d'une source, mix compris. */
export function resetSource(session, id) {
  indexOfSource(session, id);
  return edit(session, (draft) => resetFixedStages(draft, 'source', id));
}

export function setOutputStage(session, output, stage, value, partial = false) {
  checkOutput(output);
  if (!OUTPUT_STAGES.includes(stage)) throw fail('VALIDATION', `Étage de sortie inconnu : ${stage}.`);
  const target = session.outputs[output];
  const data = parse(Output.shape[stage], stageValue(target[stage], value, partial), `Étage ${stage}`);
  return edit(session, (draft) =>
    setFixedStage(draft, 'output', output, stage, data, keptVariant(target.variants?.[stage], data)),
  );
}

export function selectProcessingVariant(session, id, variant) {
  const { scope, stage, native } = variant;
  const settings = native ? variant.settings : { ...variant.settings, inserted: true };
  const next =
    scope === 'source' ? setSourceStage(session, id, stage, settings) : setOutputStage(session, id, stage, settings);
  return edit(next, (draft) => {
    const step = fixedStep(ownerLane(draft, scope, id), stage);
    if (native) {
      delete step.variant;
      delete step.variantId;
    } else step.variant = clone(variant);
  });
}

export function setOutputChannels(session, output, firstChannel) {
  checkOutput(output);
  if (![1, 3, 5, 7].includes(firstChannel)) throw fail('VALIDATION', 'La paire doit être 1/2, 3/4, 5/6 ou 7/8.');
  return edit(session, (draft) => {
    draft.outputChannels[output] = firstChannel;
  });
}

/** Paire physique de Master ou Cue (identifiant TimoxVasio du canal gauche), ou null pour la retirer. */
export function setOutputDestination(session, output, endpointId) {
  checkOutput(output);
  const value = parse(OutputDestinations.shape[output], endpointId ?? null, 'Paire physique');
  return edit(session, (draft) => {
    draft.outputDestinations = { master: null, cue: null, ...draft.outputDestinations, [output]: value };
  });
}

/** Remise aux valeurs par défaut d'un étage de sortie. */
export function resetOutputStage(session, output, stage) {
  checkOutput(output);
  if (!OUTPUT_STAGES.includes(stage)) throw fail('VALIDATION', `Étage de sortie inconnu : ${stage}.`);
  return edit(session, (draft) => setFixedStage(draft, 'output', output, stage, defaultOutput()[stage], null));
}

/** Remise aux valeurs par défaut de tous les étages d'une sortie, volume compris. */
export function resetOutput(session, output) {
  checkOutput(output);
  return edit(session, (draft) => resetFixedStages(draft, 'output', output));
}

/** Remise aux valeurs par défaut de tous les traitements : chaque source (mix compris), Master et Cue. Sources et canaux inchangés. */
export function resetAllProcessing(session) {
  return edit(session, (draft) => {
    for (const source of draft.sources) resetFixedStages(draft, 'source', source.id);
    for (const output of ['master', 'cue']) resetFixedStages(draft, 'output', output);
  });
}

export function copyMasterToCue(session) {
  const master = session.outputs.master;
  return edit(session, (draft) => {
    for (const stage of OUTPUT_STAGES)
      setFixedStage(draft, 'output', 'cue', stage, master[stage], master.variants?.[stage] ?? null);
  });
}

/**
 * Remplace sources, couloirs et canaux par un contenu de preset ou de session validé.
 * Les révisions des couloirs continuent celles de la session en cours.
 */
export function replaceSessionContent(session, content) {
  const shape = Session.shape;
  const sources = parse(z.array(SourceIdentity), migrateLegacyOutputFields(content)?.sources, 'Sources');
  const lanes = parse(shape.lanes, content?.lanes, 'Couloirs');
  const seq = parse(shape.nextSourceSeq, content?.nextSourceSeq, 'nextSourceSeq');
  const ids = new Set(sources.map((s) => s.id));
  if (ids.size !== sources.length) throw fail('VALIDATION', 'Identifiants de source en double.');
  for (const source of sources) {
    const previous = session.sources.find((s) => s.id === source.id);
    source.nextInputSeq = Math.max(source.nextInputSeq, previous?.nextInputSeq ?? 1);
  }
  for (const source of sources) if (source.file) source.file.playing = false;
  checkSourceInputs(sources);
  checkLaneOwners(sources, lanes);
  normalizeFixedSettings(lanes);
  const incoming = {
    version: 5,
    nextSourceSeq: Math.max(session.nextSourceSeq, seq),
    sources: clone(sources),
    outputChannels: parse(shape.outputChannels, content?.outputChannels, 'Canaux de sortie'),
    // Seuls les modèles explicites contiennent les paires physiques, y compris les déconnexions.
    outputDestinations:
      content.outputDestinations === undefined
        ? { master: null, cue: null, ...session.outputDestinations }
        : parse(shape.outputDestinations, content.outputDestinations, 'Sorties physiques'),
    lanes: clone(lanes),
  };
  const result = materialize(incoming, session);
  for (const source of result.sources) parse(Source, source, `Source ${source.id}`);
  return result;
}

/**
 * Contenu d'un preset appliqué à la session : remplace sources, couloirs et canaux. nextSourceSeq ne recule
 * jamais (identifiants jamais réutilisés) : maximum de la valeur courante et du suivant du preset.
 */
export function applyPreset(session, content) {
  const seqs = (content?.sources ?? []).map((s) => Number(/^src-(\d+)$/.exec(s.id)?.[1] ?? 0));
  const nextSourceSeq = Math.max(1, ...seqs.map((n) => n + 1));
  return replaceSessionContent(session, { ...content, nextSourceSeq });
}
