import {
  Session,
  SourceCreate,
  SourcePatch,
  SourceProcessing,
  CompBand,
  Crossover,
  Output,
  SOURCE_STAGES,
  OUTPUT_STAGES,
  BAND_GROUPS,
  defaultSourceProcessing,
  defaultOutput,
} from '../contract/schemas.js';
import { ApiError, codes } from '../contract/errors.js';
import { assignInputs, contiguousInputs, migrateSourceInputs, checkSourceInputs } from './source-inputs.js';

import { synchronizeLanes } from './session-lanes.js';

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

function clearVariant(target, stage) {
  if (!target.variants) return;
  delete target.variants[stage];
  if (Object.keys(target.variants).length === 0) delete target.variants;
}

function clearIncompatibleVariant(target, stage, settings) {
  const active = target.variants?.[stage];
  if (active && (settings.inserted === false || (settings.model !== undefined && settings.model !== active.model))) {
    clearVariant(target, stage);
  }
}

/** Normalise les anciennes sessions et les contenus de presets avant validation stricte. */
export function migrateLegacyOutputFields(value) {
  if (value === null || typeof value !== 'object') return value;
  const next = clone(value);
  const content = next.content ?? next;
  if (Array.isArray(content.sources)) content.sources = content.sources.map(migrateSourceInputs);
  const outputs = next.outputs ?? next.content?.outputs;
  if (outputs) {
    for (const output of Object.values(outputs)) {
      if (output?.compressor) delete output.compressor.fadeSeconds;
    }
  }
  return next;
}

export function emptySession() {
  return synchronizeLanes({
    version: 3,
    nextSourceSeq: 1,
    sources: [],
    outputs: { master: defaultOutput(), cue: defaultOutput() },
    outputChannels: { master: 1, cue: 3 },
  });
}

export { checkSourceInputs as validateChannels };

function indexOfSource(session, id) {
  const i = session.sources.findIndex((s) => s.id === id);
  if (i < 0) throw fail('NOT_FOUND', `Source inconnue : ${id}.`);
  return i;
}

function withSource(session, i, source) {
  const next = clone(session);
  next.sources[i] = source;
  return synchronizeLanes(next, session);
}

export function addSource(session, input, capacity) {
  const data = parse(SourceCreate, input, 'Source');
  const source = assignInputs(
    {
      id: 'src-' + session.nextSourceSeq,
      ...(data.name && { name: data.name }),
      processing: defaultSourceProcessing(),
    },
    data.inputs ?? contiguousInputs(data.firstChannel, data.width),
  );
  checkSourceInputs([...session.sources, source], capacity);
  const next = clone(session);
  next.sources.push(source);
  next.nextSourceSeq = session.nextSourceSeq + 1;
  return { session: synchronizeLanes(next, session), source: clone(source) };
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
  if (data.inputs) source = assignInputs(source, data.inputs);
  else if (data.firstChannel !== undefined || data.width !== undefined) {
    const entries = contiguousInputs(data.firstChannel ?? source.firstChannel, data.width ?? source.width).map(
      (input, index) => ({ ...source.inputs[index], ...input }),
    );
    source = assignInputs(source, entries);
  }
  const sources = session.sources.map((s, k) => (k === i ? source : s));
  checkSourceInputs(sources, capacity);
  return withSource(session, i, source);
}

export function removeSource(session, id) {
  const i = indexOfSource(session, id);
  const next = clone(session);
  next.sources.splice(i, 1);
  return synchronizeLanes(next, session);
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
  const data = parse(
    SourceProcessing.shape[stage],
    stageValue(session.sources[i].processing[stage], value, partial),
    `Étage ${stage}`,
  );
  const source = clone(session.sources[i]);
  source.processing[stage] = data;
  clearIncompatibleVariant(source, stage, data);
  return withSource(session, i, source);
}

export function setSourceBand(session, id, band, value, partial = false) {
  const i = indexOfSource(session, id);
  if (!BAND_GROUPS.includes(band)) throw fail('VALIDATION', `Bande inconnue : ${band}.`);
  const data = parse(
    band === 'crossover' ? Crossover : CompBand,
    stageValue(session.sources[i].processing.bandCompressor[band], value, partial),
    `Bande ${band}`,
  );
  const source = clone(session.sources[i]);
  source.processing.bandCompressor[band] = data;
  return withSource(session, i, source);
}

/** Remise aux valeurs par défaut d'un étage de source (tout étage de SOURCE_STAGES). */
export function resetSourceStage(session, id, stage) {
  const i = indexOfSource(session, id);
  if (!SOURCE_STAGES.includes(stage)) throw fail('VALIDATION', `Étage de source inconnu : ${stage}.`);
  const source = clone(session.sources[i]);
  source.processing[stage] = defaultSourceProcessing()[stage];
  clearVariant(source, stage);
  return withSource(session, i, source);
}

/** Remise aux valeurs par défaut d'une bande (ou de la répartition) du compresseur multibande. */
export function resetSourceBand(session, id, band) {
  const i = indexOfSource(session, id);
  if (!BAND_GROUPS.includes(band)) throw fail('VALIDATION', `Bande inconnue : ${band}.`);
  const source = clone(session.sources[i]);
  source.processing.bandCompressor[band] = defaultSourceProcessing().bandCompressor[band];
  return withSource(session, i, source);
}

/** Remise aux valeurs par défaut de toute la chaîne d'une source, mix compris. */
export function resetSource(session, id) {
  const i = indexOfSource(session, id);
  const source = clone(session.sources[i]);
  source.processing = defaultSourceProcessing();
  delete source.variants;
  return withSource(session, i, source);
}

export function setOutputStage(session, output, stage, value, partial = false) {
  if (output !== 'master' && output !== 'cue') throw fail('NOT_FOUND', `Sortie inconnue : ${output}.`);
  if (!OUTPUT_STAGES.includes(stage)) throw fail('VALIDATION', `Étage de sortie inconnu : ${stage}.`);
  const data = parse(Output.shape[stage], stageValue(session.outputs[output][stage], value, partial), `Étage ${stage}`);
  const next = clone(session);
  next.outputs[output][stage] = data;
  clearIncompatibleVariant(next.outputs[output], stage, data);
  return synchronizeLanes(next, session);
}

export function selectProcessingVariant(session, id, variant) {
  const { scope, stage, native } = variant;
  const settings = native ? variant.settings : { ...variant.settings, inserted: true };
  const next =
    scope === 'source' ? setSourceStage(session, id, stage, settings) : setOutputStage(session, id, stage, settings);
  const target = scope === 'source' ? next.sources[indexOfSource(next, id)] : next.outputs[id];
  if (native) clearVariant(target, stage);
  else target.variants = { ...target.variants, [stage]: clone(variant) };
  return synchronizeLanes(next, session);
}

export function setOutputChannels(session, output, firstChannel) {
  if (output !== 'master' && output !== 'cue') throw fail('NOT_FOUND', `Sortie inconnue : ${output}.`);
  if (![1, 3, 5, 7].includes(firstChannel)) throw fail('VALIDATION', 'La paire doit être 1/2, 3/4, 5/6 ou 7/8.');
  const next = clone(session);
  next.outputChannels[output] = firstChannel;
  return synchronizeLanes(next, session);
}

function checkOutput(output) {
  if (output !== 'master' && output !== 'cue') throw fail('NOT_FOUND', `Sortie inconnue : ${output}.`);
}

/** Remise aux valeurs par défaut d'un étage de sortie. */
export function resetOutputStage(session, output, stage) {
  checkOutput(output);
  if (!OUTPUT_STAGES.includes(stage)) throw fail('VALIDATION', `Étage de sortie inconnu : ${stage}.`);
  const next = clone(session);
  next.outputs[output][stage] = defaultOutput()[stage];
  clearVariant(next.outputs[output], stage);
  return synchronizeLanes(next, session);
}

/** Remise aux valeurs par défaut de tous les étages d'une sortie, volume compris. */
export function resetOutput(session, output) {
  checkOutput(output);
  const next = clone(session);
  next.outputs[output] = defaultOutput();
  return synchronizeLanes(next, session);
}

/** Remise aux valeurs par défaut de tous les traitements : chaque source (mix compris), Master et Cue. Sources et canaux inchangés. */
export function resetAllProcessing(session) {
  const next = clone(session);
  for (const source of next.sources) {
    source.processing = defaultSourceProcessing();
    delete source.variants;
  }
  next.outputs = { master: defaultOutput(), cue: defaultOutput() };
  return synchronizeLanes(next, session);
}

export function copyMasterToCue(session) {
  const next = clone(session);
  next.outputs.cue = clone(session.outputs.master);
  return synchronizeLanes(next, session);
}

export function replaceSessionContent(session, content) {
  const shape = Session.shape;
  const sources = parse(shape.sources, migrateLegacyOutputFields(content)?.sources, 'Sources');
  const outputs = parse(shape.outputs, migrateLegacyOutputFields({ outputs: content?.outputs }).outputs, 'Sorties');
  const seq = parse(shape.nextSourceSeq, content?.nextSourceSeq, 'nextSourceSeq');
  const ids = new Set(sources.map((s) => s.id));
  if (ids.size !== sources.length) throw fail('VALIDATION', 'Identifiants de source en double.');
  for (const source of sources) {
    const previous = session.sources.find((s) => s.id === source.id);
    source.nextInputSeq = Math.max(source.nextInputSeq, previous?.nextInputSeq ?? 1);
  }
  checkSourceInputs(sources);
  const incoming = {
    version: 3,
    nextSourceSeq: Math.max(session.nextSourceSeq, seq),
    sources: clone(sources),
    outputs: clone(outputs),
    outputChannels: parse(shape.outputChannels, content?.outputChannels, 'Canaux de sortie'),
    ...(content?.lanes !== undefined && { lanes: parse(shape.lanes, content.lanes, 'Couloirs') }),
  };
  // Le preset fournit son routage complet. Seules les révisions viennent de la session en cours.
  return synchronizeLanes(incoming, { sources, lanes: session.lanes });
}

/**
 * Contenu d'un preset appliqué à la session : remplace sources et sorties. nextSourceSeq ne recule
 * jamais (identifiants jamais réutilisés) : maximum de la valeur courante et du suivant du preset.
 */
export function applyPreset(session, content) {
  const seqs = (content?.sources ?? []).map((s) => Number(/^src-(\d+)$/.exec(s.id)?.[1] ?? 0));
  const nextSourceSeq = Math.max(1, ...seqs.map((n) => n + 1));
  return replaceSessionContent(session, { ...content, nextSourceSeq });
}
