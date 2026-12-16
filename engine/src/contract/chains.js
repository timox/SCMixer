import { stageActivation, STAGE_LABELS } from './descriptors.js';
import { outputSynthDefEntry, synthDefEntry, SYNTHDEF_CATALOG } from './synthdef-catalog.js';

/**
 * Chaînes de traitement publiées par GET /api/sources/{id}/processing-graph et
 * GET /api/outputs/{output}/processing-graph : étages dans l'ordre du signal, libellé, état, modèle et
 * documentation des UGens SuperCollider effectivement utilisés (selon le modèle et la largeur courants).
 */

/** Ordre du signal d'une source (sc/source-defs.scd, sc/graph.scd ~mxCreateSource). */
export const SOURCE_GRAPH_ORDER = [
  'input',
  'smoothing',
  'inputCompressor',
  'eq',
  'hp',
  'lp',
  'pitch',
  'bandCompressor',
  'mix',
];

/** Ordre du signal d'une sortie (sc/graph.scd, SynthDef de traitement de sortie). */
export const OUTPUT_GRAPH_ORDER = ['infraHpf', 'sideHpf', 'eq', 'mix', 'clipper', 'compressor', 'limiter'];

/** Page d'aide d'une classe de la bibliothèque standard de SuperCollider. */
export const SC_DOC_BASE = 'https://doc.sccode.org/Classes/';

const doc = (name) => ({ name, url: `${SC_DOC_BASE}${name}.html` });
/** UGen propre au projet (plug-in local) : pas de page d'aide en ligne. */
const localDoc = (name) => ({ name, url: null });

const LAG = doc('Lag');
const EQ_DOCS = [doc('Select'), doc('BLowShelf'), doc('BPeakEQ'), doc('BHiShelf'), doc('BBandStop'), doc('BPF'), LAG];

function sourceDocs(stage, settings, width) {
  switch (stage) {
    case 'input':
      return [doc('SoundIn'), LAG];
    case 'smoothing':
      return [doc('Delay2'), doc('SOS'), LAG];
    case 'inputCompressor':
      return [doc('Compander'), LAG];
    case 'eq':
      return EQ_DOCS;
    case 'hp':
    case 'lp':
      return [doc(synthDefEntry(stage, settings.model).ugen), LAG];
    case 'pitch':
      return [doc('PitchShift'), doc('XFade2'), LAG];
    case 'bandCompressor':
      return [doc('LPF'), doc('HPF'), doc('Compander'), LAG];
    case 'mix':
      if (width === 1) return [doc('Pan2'), LAG];
      return [doc(settings.useSplay ? 'Splay' : 'Mix'), doc('Balance2'), LAG];
    default:
      throw new Error(`Étage de source sans documentation : ${stage}.`);
  }
}

function outputDocs(stage, settings) {
  switch (stage) {
    case 'infraHpf':
    case 'sideHpf':
      return [doc('HPF'), LAG];
    case 'eq':
      return EQ_DOCS;
    case 'mix':
      return [LAG];
    case 'clipper':
      return [doc('Clip'), LAG];
    case 'limiter':
      return [doc('Limiter'), LAG];
    case 'compressor': {
      const entry = outputSynthDefEntry('compressor', settings.model);
      const docs = (entry.implementation || [entry.ugen]).map((ugen) =>
        ugen === 'MixetteFaustRMS' ? localDoc(ugen) : doc(ugen),
      );
      if (entry.implementation) docs.unshift(doc(entry.ugen));
      return [...docs, LAG];
    }
    default:
      throw new Error(`Étage de sortie sans documentation : ${stage}.`);
  }
}

function configuredActive(settings) {
  const activation = stageActivation(settings);
  return settings.inserted !== false && (!activation || settings[activation.field] === activation.active);
}

export function sourceStageOrder(session, sourceId) {
  const lane = session?.lanes?.find((l) => l.sourceId === sourceId);
  return (
    lane?.steps
      .filter((s) => s.type === 'processing' && !s.custom && SOURCE_GRAPH_ORDER.includes(s.stage))
      .map((s) => s.stage) ?? SOURCE_GRAPH_ORDER
  );
}

function sourceEnabled(stage, settings) {
  if (settings?.inserted === false) return false;
  switch (stage) {
    // blend = -1 : chemin direct seul (XFade2), la transposition n'agit pas.
    case 'pitch':
      return settings.blend > -1;
    case 'bandCompressor':
      return ['low', 'mid', 'high'].some((band) => configuredActive(settings[band]));
    case 'mix':
      return !settings.mute;
    default:
      return configuredActive(settings);
  }
}

function confirmedModel(scope, id, stage, definitions, width, variant) {
  const definition = definitions?.get(`${id}:${stage}`);
  if (variant && definition === variant.def.replace('{width}', width)) return variant.id;
  return (
    SYNTHDEF_CATALOG[scope][stage]?.models.find(({ def }) => def.replace('{width}', width) === definition)?.id ?? null
  );
}

/** Chaîne d'une source, avec identité du modèle confirmée par scsynth. */
export function sourceGraph(source, definitions, session) {
  const steps = session?.lanes?.find((lane) => lane.sourceId === source.id)?.steps;
  return sourceStageOrder(session, source.id).map((stage) => {
    const settings = source.processing[stage];
    const variant = source.variants?.[stage];
    const requestedModel = variant?.id ?? (stage === 'hp' || stage === 'lp' ? settings.model : null);
    return {
      stage,
      ...(stage !== 'input' &&
        settings.inserted !== false &&
        steps && { beforeStep: steps.find((s) => s.stage === stage)?.id }),
      label: STAGE_LABELS.source[stage],
      enabled: sourceEnabled(stage, settings),
      inserted: stage === 'input' || stage === 'mix' ? null : settings.inserted !== false,
      requestedModel,
      loadedModel: confirmedModel('source', source.id, stage, definitions, source.width, variant),
      ...(variant && { variantName: variant.name }),
      // Source fichier : la prise est le lecteur de fichier (VDiskIn), pas SoundIn.
      docs:
        stage === 'input' && source.file
          ? [doc('VDiskIn'), doc('BufRateScale')]
          : sourceDocs(stage, settings, source.width),
    };
  });
}

/** Chaîne d'une sortie, avec identité du modèle confirmée par scsynth. */
export function outputGraph(output, id, definitions) {
  return OUTPUT_GRAPH_ORDER.map((stage) => {
    const settings = output[stage];
    const variant = output.variants?.[stage];
    const requestedModel = variant?.id ?? (stage === 'compressor' ? settings.model : null);
    const plugin = stage === 'compressor' || stage === 'limiter';
    const inserted = plugin ? settings.inserted : null;
    const loadedModel = confirmedModel('output', id, stage, definitions, 2, variant);
    return {
      stage,
      label: STAGE_LABELS.output[stage],
      enabled: configuredActive(settings),
      inserted,
      requestedModel,
      loadedModel,
      ...(variant && { variantName: variant.name }),
      docs: outputDocs(stage, settings),
    };
  });
}
