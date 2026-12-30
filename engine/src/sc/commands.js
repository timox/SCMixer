import { ApiError } from '../contract/errors.js';
import { isDeepStrictEqual } from 'node:util';
import { SOURCE_STAGES, BAND_GROUPS, EQ_BENCH_METHODS } from '../contract/schemas.js';
import { sourceControls, outputControls, bandCompressorControls } from '../contract/controls.js';
import { VIZ_FRAMES, VIZ_RATE_HZ } from '../contract/viz.js';
import { LANE_SPECTRUM_BANDS_HZ, LANE_SPECTRUM_RATE_HZ } from '../contract/analyzer.js';
import { inputChannels, inputGroups, sameInputRouting } from '../session/source-inputs.js';
import { SOURCE_GRAPH_ORDER } from '../contract/chains.js';
import { vstSteps, planDiff, sourceFixedOrder, sourceFixedPlan, outputFixedPlan } from './lane-plan.js';
import { parseSpectrumPoint, rootLane } from '../contract/lanes.js';

function laneSends(session, lane) {
  const gain = (output) => {
    const target = session.lanes.find((l) => l.outputId === output);
    const send = lane.destinations.find((d) => d.laneId === target?.id);
    return send && !send.mute ? Math.fround(10 ** (send.levelDb / 20)) : 0;
  };
  // Le départ Cue n'existe que comme destination du couloir : il est toujours transmis (cueOverride).
  return [gain('master'), gain('cue')];
}

function matrixActive(session) {
  return session?.lanes?.some(
    (l) =>
      l.kind === 'bus' ||
      (l.kind === 'output' && (l.destinations.length > 1 || l.destinations.some((d) => d.mute || d.levelDb))),
  );
}

// Seules ces propriétés alimentent le plan ; ni le nom, ni les réglages des traitements, ni la révision.
function matrixRows(session) {
  return (session?.lanes ?? [])
    .filter((lane) => lane.kind !== 'band')
    .map(({ id, kind, sourceId, outputId, width, destinations }) => ({
      id,
      kind,
      sourceId,
      outputId,
      width: width ?? (kind === 'source' ? session.sources.find((s) => s.id === sourceId)?.width : undefined),
      destinations,
    }));
}

// A matrix edge copies one channel and Out adds all edges meeting the same target.
function matrixPlan(lanes) {
  const byId = new Map(lanes.map((l) => [l.id, l]));
  const ordered = [],
    seen = new Set(),
    visiting = new Set();
  function visit(lane) {
    if (visiting.has(lane.id)) throw new Error('Créerait une boucle.');
    if (seen.has(lane.id)) return;
    visiting.add(lane.id);
    for (const dest of lane.destinations) {
      const target = byId.get(dest.laneId);
      if (target?.kind === 'bus') visit(target);
    }
    visiting.delete(lane.id);
    seen.add(lane.id);
    ordered.unshift(lane);
  }
  lanes.filter((l) => l.kind === 'bus').forEach(visit);
  const buses = ordered.map((l) => '[' + JSON.stringify(l.id) + ',' + number(l.width) + ']');
  const edges = [],
    writers = [],
    sources = new Set();
  for (const lane of lanes) {
    const id = lane.sourceId ?? lane.outputId ?? lane.id;
    for (const [i, d] of lane.destinations.entries()) {
      const meter = JSON.stringify(lane.id + '/destination/' + i);
      const gain = d.mute ? 0 : Math.fround(10 ** ((d.levelDb ?? 0) / 20));
      if (d.kind === 'physical') {
        if (i === 0) writers.push('[' + oneOf(OUTPUTS, lane.outputId) + ',' + number(gain) + ']');
        else
          for (const k of [0, 1])
            edges.push(
              '[\\output,' +
                JSON.stringify(id) +
                ',' +
                k +
                ',\\physical,"",' +
                (d.firstChannel - 1 + k) +
                ',' +
                number(gain) +
                ',' +
                meter +
                ',' +
                k +
                ']',
            );
      } else if (lane.kind === 'bus' || byId.get(d.laneId)?.kind === 'bus') {
        const target = byId.get(d.laneId);
        const fromWidth = lane.width;
        if (!d.channelMap?.length || d.channelMap.some((p) => p.from > fromWidth || p.to > (target.width ?? 2)))
          throw new ApiError('VALIDATION', 400, 'La largeur du couloir ne permet pas cette affectation de canaux.');
        if (lane.kind === 'source') sources.add(lane.sourceId);
        for (const { from, to } of d.channelMap)
          edges.push(
            '[' +
              [
                oneOf(['source', 'bus'], lane.kind),
                JSON.stringify(id),
                number(from - 1),
                oneOf(['bus', 'output'], target.kind),
                JSON.stringify(target.outputId ?? target.id),
                number(to - 1),
                number(gain),
                meter,
                number(to - 1),
              ].join(',') +
              ']',
          );
      }
    }
  }
  return {
    code: '~mxApplyMatrix.([' + buses.join(',') + '],[' + edges.join(',') + '],[' + writers.join(',') + '])',
    sources,
  };
}

function matrixCode(session, previous, rebuiltSources) {
  if (!matrixActive(session) && !matrixActive(previous)) return '';
  const rows = matrixRows(session),
    old = matrixRows(previous);
  const unchanged = previous && isDeepStrictEqual(rows, old);
  if (unchanged && !rebuiltSources.size) return '';
  const plan = matrixPlan(rows);
  // Les indices de bus privés sont résolus dans sclang, même si les arêtes logiques sont inchangées.
  if (
    !previous ||
    [...plan.sources].some((id) => rebuiltSources.has(id)) ||
    (!unchanged && plan.code !== matrixPlan(old).code)
  )
    return plan.code;
  return '';
}

// Solo et sourdine des couloirs routés ; ceux des bandes passent par leur sommateur (lane-splitters).
function monitorSends(session) {
  const lanes = session?.lanes;
  if (!lanes?.some((l) => l.kind !== 'band' && (l.solo || l.mute))) return session;
  const solo = lanes.filter((l) => l.kind !== 'band' && l.solo).map((l) => l.id);
  const ancestors = new Set(solo),
    descendants = new Set(solo);
  for (let i = 0; i < lanes.length; i++) {
    let changed = false;
    for (const lane of lanes)
      for (const dest of lane.destinations) {
        if (dest.kind !== 'lane') continue;
        if (ancestors.has(dest.laneId) && !ancestors.has(lane.id)) {
          ancestors.add(lane.id);
          changed = true;
        }
        if (descendants.has(lane.id) && !descendants.has(dest.laneId)) {
          descendants.add(dest.laneId);
          changed = true;
        }
      }
    if (!changed) break;
  }
  return {
    ...session,
    lanes: lanes.map((lane) => ({
      ...lane,
      destinations: lane.destinations.map((d) =>
        lane.mute || (solo.length && !descendants.has(lane.id) && !ancestors.has(d.laneId)) ? { ...d, mute: true } : d,
      ),
    })),
  };
}

function nativeMeterBindings(session) {
  return (session?.lanes ?? []).flatMap((lane) => {
    if (lane.kind === 'bus' || lane.kind === 'band') return [];
    const key = (i) => JSON.stringify(lane.id + '/destination/' + i);
    if (lane.kind === 'output') return ['[' + oneOf(OUTPUTS, lane.outputId) + ',[' + key(0) + ',' + key(0) + ']]'];
    const targets = ['master', 'cue'].flatMap((output) => {
      const id = session.lanes.find((l) => l.outputId === output)?.id;
      const i = lane.destinations.findIndex((d) => d.laneId === id);
      return Array(2).fill(i < 0 ? 'nil' : key(i));
    });
    return ['[' + sourceId(lane.sourceId) + ',[' + targets.join(',') + ']]'];
  });
}

export function laneSendCode(session, previous, rebuilt = false) {
  session = monitorSends(session);
  previous = monitorSends(previous);
  const commands = [];
  const rebuiltSources = new Set(
    session.sources
      .filter((source) =>
        sourceNeedsRebuild(
          source,
          previous?.sources.find((s) => s.id === source.id),
          rebuilt,
        ),
      )
      .map((source) => source.id),
  );
  for (const lane of session.lanes ?? []) {
    if (lane.kind !== 'source') continue;
    const old = previous && sourceLaneOf(previous, lane.sourceId);
    const key = lane.sidechainSourceId;
    if (key || old?.sidechainSourceId) {
      // Un keyBus est un paramètre du nœud fixe inputCompressor, pas de tout le couloir.
      const compressor = sourceFixedOrder(lane).find(({ key }) => key === 'inputCompressor');
      const oldCompressor = old && sourceFixedOrder(old).find(({ key }) => key === 'inputCompressor');
      const newNode = rebuiltSources.has(lane.sourceId) || compressor?.step.id !== oldCompressor?.step.id;
      if (compressor && (key ? newNode || key !== old?.sidechainSourceId || rebuiltSources.has(key) : !newNode))
        commands.push('~mxSidechain.(' + sourceId(lane.sourceId) + ', ' + (key ? sourceId(key) : 'nil') + ')');
    }
    // Les créations et reconstructions portent déjà leurs envois dans les arguments du nouveau mix.
    if (rebuiltSources.has(lane.sourceId)) continue;
    const sends = laneSends(session, lane);
    if (old && isDeepStrictEqual(laneSends(previous, old), sends)) continue;
    commands.push('~mxSetLaneSends.(' + [sourceId(lane.sourceId), ...sends.map(number)].join(', ') + ')');
  }
  const native = nativeMeterBindings(session);
  if (native.length && (!previous || rebuiltSources.size || !isDeepStrictEqual(native, nativeMeterBindings(previous))))
    commands.push('~mxLinkNativeMeters.([' + native.join(',') + '])');
  commands.push(matrixCode(session, previous, rebuiltSources));
  return commands.filter(Boolean).join('; ');
}

const OUTPUTS = ['master', 'cue'];
const SOURCE_ID = /^src-\d+$/;
const IDENT = /^[A-Za-z][A-Za-z0-9]*$/;

function number(value) {
  if (typeof value !== 'number' || !Number.isFinite(value)) {
    throw new Error(`Nombre fini attendu : ${value}`);
  }
  return String(value);
}

function scValue(value) {
  if (typeof value === 'number') return number(value);
  if (typeof value === 'boolean') return value ? '1' : '0';
  if (typeof value === 'string') {
    if (!IDENT.test(value)) throw new Error(`Symbole invalide : ${value}`);
    return `\\${value}`;
  }
  if (value !== null && typeof value === 'object' && !Array.isArray(value)) return toScEvent(value);
  throw new Error('Valeur non convertible en sclang');
}

export function toScEvent(obj) {
  if (obj === null || typeof obj !== 'object' || Array.isArray(obj)) {
    throw new Error('Objet attendu');
  }
  const fields = Object.entries(obj).map(([key, value]) => {
    if (!IDENT.test(key)) throw new Error(`Nom de champ invalide : ${key}`);
    return `${key}: ${scValue(value)}`;
  });
  return `(${fields.join(', ')})`;
}

function sourceId(id) {
  if (typeof id !== 'string' || !SOURCE_ID.test(id)) throw new Error(`Identifiant de source invalide : ${id}`);
  return `"${id}"`;
}

function oneOf(list, value, label) {
  if (!list.includes(value)) throw new Error(`${label} inconnu : ${value}`);
  return `\\${value}`;
}

/** Traitement complet -> Event de contrôles par étage (noms de contrôles : src/contract/controls.js). */
function processingEvent(processing) {
  const proc = {};
  // La présence (inserted) n'est pas un contrôle, mais ~mxCreateSource la lit pour ne créer que les étages
  // présents (couloir vide) : elle accompagne les contrôles de chaque étage qui la porte.
  const presence = (value) => ('inserted' in (value ?? {}) ? { inserted: value.inserted } : {});
  for (const stage of SOURCE_STAGES)
    proc[stage] = { ...presence(processing[stage]), ...sourceControls(stage, processing[stage]) };
  proc.bandCompressor = {
    ...presence(processing.bandCompressor),
    ...Object.fromEntries(BAND_GROUPS.map((group) => [group, sourceControls(group, processing.bandCompressor[group])])),
  };
  return proc;
}

/** Event sclang du traitement complet (contrôles par étage) : forme du paramètre `proc` de ~mxAddSource. */
export function processingEventCode(processing) {
  return toScEvent(processingEvent(processing));
}

/** Event sclang d'un étage de sortie (noms de contrôles) : forme des `controls` des opérations de ~mxOutputApply. */
export function outputStageEventCode(stage, value) {
  return toScEvent(outputControls(stage, value));
}

function mixSides(source) {
  // Source fichier : une largeur de 2 forme une paire gauche/droite, une largeur de 1 est centrée.
  if (source.file) return source.width === 2 ? '-1, 1' : '0';
  return inputGroups(source)
    .flatMap((group) => (group.length === 2 ? [-1, 1] : [0]))
    .join(', ');
}

/** Dernier argument : event sclang du fichier lu par une source fichier (rien pour une source TimoxVasio). */
function sourceFileCode(source) {
  const file = source.file;
  if (!file) return '';
  return `, (path: ${JSON.stringify(file.path)}, playing: ${file.playing === true}, loop: ${file.loop === true})`;
}

// Envois effectifs du couloir (solo/sourdine inclus), avant activation du nouveau groupe.
function sourceCommand(action, source, meterId, session) {
  if (!Number.isInteger(meterId) || meterId < 0) throw new Error(`meterId invalide : ${meterId}`);
  const proc = processingEvent(source.processing);
  const [masterSend, cueOverride] = laneSends(session, sourceLaneOf(session, source.id));
  Object.assign(proc.mix, { masterSend, cueOverride });
  return `~mx${action}.(${sourceId(source.id)}, ${meterId}, [${inputChannels(source).map(number).join(', ')}], ${number(source.width)}, ${toScEvent(proc)}, [${mixSides(source)}]${sourceFileCode(source)})`;
}

export function addSourceCode(source, meterId, session) {
  return sourceCommand('AddSource', source, meterId, monitorSends(session));
}

/** Lecture, pause ou boucle d'une source fichier, réglées en place sur son lecteur. */
export function sourceFileSetCode(source) {
  return `~mxSourceFileSet.(${sourceId(source.id)}, (playing: ${source.file.playing ? 1 : 0}, loop: ${source.file.loop ? 1 : 0}))`;
}

/** « Revenir au début » d'une source fichier : nouveau lecteur confirmé par scsynth, puis bascule. */
export function sourceFileRestartCode(source) {
  return `~mxSourceFileRestart.(${sourceId(source.id)}, (playing: ${source.file.playing ? 1 : 0}, loop: ${source.file.loop ? 1 : 0}))`;
}

/** Remplacement d'une source existante (déplacement) : préparation des nœuds candidats puis fondu enchaîné en un seul bundle. */
export function replaceSourceCode(source, meterId, session) {
  return sourceCommand('ReplaceSource', source, meterId, monitorSends(session));
}

export function removeSourceCode(id) {
  return `~mxRemoveSource.(${sourceId(id)})`;
}

export function setSourceVizCode(id, enabled) {
  return `~mxSetViz.(${sourceId(id)}, ${enabled}, ${VIZ_FRAMES}, ${VIZ_RATE_HZ})`;
}

export function outputChannelsCode(output, firstChannel) {
  if (!OUTPUTS.includes(output)) throw new Error(`Sortie invalide : ${output}`);
  if (![1, 3, 5, 7].includes(firstChannel)) throw new Error(`Paire de sortie invalide : ${firstChannel}`);
  return `~mxSetOutputChannels.(\\${output}, ${firstChannel})`;
}

export function resetMoogCode(id) {
  return `~mxResetMoog.(${sourceId(id)})`;
}

export function applySessionCode(session, meterIds) {
  const monitored = monitorSends(session);
  const statements = session.sources.map((source) => {
    if (!meterIds.has(source.id)) throw new Error(`meterId manquant pour ${source.id}`);
    return sourceCommand('AddSource', source, meterIds.get(source.id), monitored);
  });
  for (const output of OUTPUTS) statements.push(outputChannelsCode(output, session.outputChannels[output]));
  return statements.join('; ');
}

/**
 * Banc compresseur : exécution de `seconds` sur signal interne ; `cases` donne, par cas, les bandes compressées
 * (transmises à sclang en drapeaux de contournement 0/1). Renvoie « statut|peak,rms|… » (graph.scd).
 */
export function compressorBenchCode(seconds, cases) {
  const list = cases.map(
    ({ compressed }) => `[${['low', 'mid', 'high'].map((b) => (compressed[b] ? 0 : 1)).join(', ')}]`,
  );
  return `~mxCompressorBenchRun.(${number(seconds)}, [${list.join(', ')}])`;
}

function eqBenchArgs({ method, parameters }) {
  return `${oneOf(EQ_BENCH_METHODS, method, 'Méthode de banc EQ')}, ${number(parameters.low)}, ${number(parameters.mid)}, ${number(parameters.high)}`;
}

/** Banc EQ : chaque fonction renvoie l'état « stopped » ou « running|méthode|low|mid|high », ou « refused|CODE ». */
export function eqBenchStartCode(bench) {
  return `~mxEqBenchStart.(${eqBenchArgs(bench)})`;
}

export function eqBenchSetCode(bench) {
  return `~mxEqBenchSet.(${eqBenchArgs(bench)})`;
}

export const EQ_BENCH_STOP_CODE = '~mxEqBenchStop.()';
export const EQ_BENCH_STATE_CODE = '~mxEqBenchState.()';

export function analyzerStartCode(bandsHz) {
  if (!Array.isArray(bandsHz) || bandsHz.length !== 31 || bandsHz.some((v) => !Number.isFinite(v) || v <= 0)) {
    throw new Error('31 fréquences positives attendues');
  }
  return `~mxAnaStart.([${bandsHz.map(number).join(', ')}])`;
}
export const ANALYZER_STOP_CODE = '~mxAnaStop.()';

/** Propriétaire SuperCollider de la fin d'un couloir : source, bus de couloir, bande ou sortie. */
function laneSpectrumOwner(lane) {
  if (lane.kind === 'source') return lane.sourceId;
  if (lane.kind === 'output') return lane.outputId;
  return lane.id;
}

/**
 * Remplace les nœuds d'analyse par ceux des couloirs `laneIds` encore présents dans la session.
 * La réponse de sclang est « ok|id,… » (couloirs sans graphe) ou « failed|message ».
 */
export function laneSpectrumCode(session, laneIds, bandsHz = LANE_SPECTRUM_BANDS_HZ, rateHz = LANE_SPECTRUM_RATE_HZ) {
  if (!Array.isArray(bandsHz) || bandsHz.length !== 31 || bandsHz.some((v) => !Number.isFinite(v) || v <= 0))
    throw new Error('31 fréquences positives attendues');
  if (!Number.isFinite(rateHz) || rateHz <= 0) throw new Error('Cadence positive attendue');
  const entries = laneProbeEntries(session, laneIds);
  return `~mxLaneSpectrumSet.([${entries.join(',')}],[${bandsHz.map(number).join(',')}],${number(rateHz)})`;
}

export function laneProbeEntries(session, laneIds) {
  // Chaque entrée : [point, nature, propriétaire, ancre]. Ancre nil : fin du couloir ; symbole : nœud fixe d'une
  // source ou d'une sortie ; chaîne : étape d'un programme de couloir, cherchée dans le couloir racine.
  const entries = [...laneIds].flatMap((point) => {
    const { laneId, after, channels } = parseSpectrumPoint(point);
    const lane = session.lanes.find((l) => l.id === laneId);
    if (!lane) return [];
    const steps = lane.steps ?? [];
    const location = (owner, anchor) =>
      '[' +
      [point, owner.kind, laneSpectrumOwner(owner)].map((v) => JSON.stringify(v)).join(',') +
      ',' +
      anchor +
      (channels ? `,${channels.first - 1},${channels.width}` : '') +
      ']';
    if (after === null) return [location(lane, 'nil')];
    let index = steps.findIndex((s) => s.id === after);
    if (after !== 'entry' && index < 0) return [];
    // Les copies et les répartiteurs contournés n'ont pas de nœud. Garder le point demandé,
    // mais lire le dernier signal disponible, sans traverser une autre bande.
    while (index >= 0) {
      const step = steps[index];
      if (step.type === 'sum') {
        const split = steps.findIndex((s) => s.id === step.splitterId);
        if (split >= 0 && split < index && steps[split].bypass) {
          index = split - 1;
          continue;
        }
      }
      if (!(step.custom && step.bypass) && step.settings?.inserted !== false) break;
      index--;
    }
    if (index < 0) return [location(lane, symbol('laneEntry'))];
    const step = steps[index];
    const root = rootLane(session.lanes, lane) ?? lane;
    const fixed = step.type === 'processing' && !step.custom && (root.kind === 'source' || root.kind === 'output');
    if (!fixed || step.inputFold) return [location(root, JSON.stringify(step.id))];
    let key = step.stage === 'bandCompressor' ? 'dyn' : step.stage;
    // Le gain se situe après les étages mobiles. S'ils sont présents, le point de
    // sortie d'Entrée précède ces traitements et ne doit pas déjà les inclure.
    if (key === 'input') {
      if (sourceFixedOrder(root)[1]?.key === 'inputGain') key = 'inputGain';
    }
    return [location(root, symbol(key))];
  });
  return entries;
}

/** Application d'un preset en un seul passage : retraits (fondu sortant), remplacements (fondu enchaîné), ajouts, puis sorties. */
export function applyPresetCode(current, next, meterIdFor) {
  const monitored = monitorSends(next);
  const kept = new Set(next.sources.map((s) => s.id));
  const existing = new Set(current.sources.map((s) => s.id));
  const statements = current.sources.filter((s) => !kept.has(s.id)).map((s) => removeSourceCode(s.id));
  for (const source of next.sources) {
    const meterId = meterIdFor(source.id);
    statements.push(sourceCommand(existing.has(source.id) ? 'ReplaceSource' : 'AddSource', source, meterId, monitored));
  }
  // Les étages de sortie sont mis en conformité par outputLaneCode (session reconstruite).
  for (const output of OUTPUTS) statements.push(outputChannelsCode(output, next.outputChannels[output]));
  return statements.join('; ');
}

export function processingModelsCode(ids, includeOutputs) {
  return `~mxProcessingModelSnapshot.([${ids.map(sourceId).join(', ')}], ${includeOutputs})`;
}

/** Rétablit uniquement les plans susceptibles d’avoir été modifiés par la commande. */
export function restoreSessionCode(previous, attempted, meterIds, viz, rebuilt = false) {
  const monitored = monitorSends(previous);
  const wanted = new Map(previous.sources.map((source) => [source.id, source]));
  const statements = [];
  for (const { id } of attempted.sources) {
    if (!wanted.has(id)) statements.push(`if(~mxSources.includesKey(${sourceId(id)})) { ${removeSourceCode(id)} }`);
  }
  const attemptedSources = new Map(attempted.sources.map((source) => [source.id, source]));
  for (const source of previous.sources) {
    const { id } = source;
    const other = attemptedSources.get(id);
    const replaced = sourceNeedsRebuild(source, other, rebuilt);
    if (replaced) {
      statements.push(
        `if(~mxSources.includesKey(${sourceId(id)})) { ${sourceCommand('ReplaceSource', source, meterIds.get(id), monitored)} } { ${sourceCommand('AddSource', source, meterIds.get(id), monitored)} }`,
      );
      if (viz?.has(id)) statements.push(setSourceVizCode(id, true));
    }
    if (
      replaced ||
      !isDeepStrictEqual(sourceFixedPlan(sourceLaneOf(previous, id)), sourceFixedPlan(sourceLaneOf(attempted, id)))
    )
      statements.push(sourceConvergeCode(previous, id));
    if (!replaced && source.file && !isDeepStrictEqual(source.file, other.file))
      statements.push(sourceFileSetCode(source));
  }
  for (const output of OUTPUTS) {
    const moved = previous.outputChannels[output] !== attempted.outputChannels[output];
    if (moved) statements.push(outputChannelsCode(output, previous.outputChannels[output]));
    if (
      rebuilt ||
      moved ||
      !isDeepStrictEqual(
        outputFixedPlan(outputLaneOf(previous, output)),
        outputFixedPlan(outputLaneOf(attempted, output)),
      )
    )
      statements.push(outputConvergeCode(previous, output));
  }
  return statements.join('; ');
}

/**
 * Enregistrement de la sortie Master (sc/recording.scd). Le chemin est transmis avec des barres obliques.
 * Réponses : « recording|<sampleRate> », « paused », « recording », « stopped » ou « refused|CODE ».
 */
export function recStartCode(file, sampleFormat) {
  return `~mxRecStart.(${JSON.stringify(file.replaceAll('\\', '/'))}, ${JSON.stringify(sampleFormat)})`;
}
export const REC_PAUSE_CODE = '~mxRecPause.()';
export const REC_RESUME_CODE = '~mxRecResume.()';
export const REC_STOP_CODE = '~mxRecStop.()';

// === Sources : opérations du plan de couloir (lot 2b du modèle couloir) ===

const SC_SYMBOL = /^[A-Za-z][A-Za-z0-9_]*$/;

function symbol(value) {
  if (typeof value !== 'string' || !SC_SYMBOL.test(value)) throw new Error(`Symbole invalide : ${value}`);
  return `\\${value}`;
}

/** Réglages d'un nœud fixe de source -> noms de contrôles de sa SynthDef. */
function nodeControls(key, values) {
  if (key === 'input' || key === 'inputGain') return sourceControls('input', values);
  if (key === 'dyn') {
    const { mxFirst, mxCount, ...groups } = values;
    return {
      ...bandCompressorControls(groups),
      ...(mxFirst !== undefined && { mxFirst }),
      ...(mxCount !== undefined && { mxCount }),
    };
  }
  return sourceControls(key, values);
}

function opEvent(fields) {
  return (
    '(' +
    Object.entries(fields)
      .filter(([, v]) => v !== undefined)
      .map(([k, v]) => `${k}: ${v}`)
      .join(', ') +
    ')'
  );
}

function sourceLaneOf(session, id) {
  return session.lanes.find((l) => l.kind === 'source' && l.sourceId === id);
}

/** Code d'opérations du plan sur les nœuds fixes : `call` (~mxSourceApply ou ~mxOutputApply) et sa cible. */
function applyCode(call, target, ops, plan) {
  return `${call}.(${target}, [${ops.join(', ')}], [${plan.map((n) => symbol(n.key)).join(', ')}])`;
}

/** Opérations minimales (planDiff) entre deux plans de nœuds fixes ; liste vide si rien ne change. */
function diffOps(before, after, controls) {
  const keys = new Map([...before, ...after].map((n) => [n.id, n.key]));
  return planDiff(before, after).map((o) =>
    opEvent({
      op: symbol(o.op),
      key: symbol(keys.get(o.id)),
      def: o.def && symbol(o.def),
      controls: o.values && toScEvent(controls(keys.get(o.id), o.values)),
      after: o.after === undefined ? undefined : o.after === null ? 'nil' : symbol(keys.get(o.after)),
    }),
  );
}

/** Mise en conformité absolue : chaque nœud du plan créé, remplacé ou réglé, les nœuds facultatifs absents retirés. */
function convergeOps(plan, controls) {
  const ops = plan.map((n, i) =>
    opEvent({
      op: '\\ensure',
      key: symbol(n.key),
      def: symbol(n.def),
      controls: toScEvent(controls(n.key, n.values)),
      after: i === 0 ? 'nil' : symbol(plan[i - 1].key),
    }),
  );
  ops.push(opEvent({ op: '\\keep', keys: `[${plan.map((n) => symbol(n.key)).join(', ')}]` }));
  return ops;
}

function sourceDiffCode(id, before, after) {
  const ops = diffOps(before, after, nodeControls);
  return ops.length ? applyCode('~mxSourceApply', sourceId(id), ops, after) : null;
}

/**
 * Mise en conformité absolue des nœuds fixes d'une source avec son plan : chaque nœud est créé, remplacé
 * ou réglé selon l'état réel de scsynth, les filtres absents du plan sont retirés, puis l'ordre est imposé.
 * Sert après une création ou un remplacement de source et pour le rétablissement après un échec.
 */
export function sourceConvergeCode(session, id) {
  const plan = sourceFixedPlan(sourceLaneOf(session, id));
  return applyCode('~mxSourceApply', sourceId(id), convergeOps(plan, nodeControls), plan);
}

function sourceNeedsRebuild(source, old, rebuilt) {
  return rebuilt || !old || !sameInputRouting(old, source);
}

/**
 * Code des nœuds fixes des sources pour passer de `previous` à `session`. Une source nouvelle, déplacée
 * (entrées ou largeur) ou reconstruite par un preset (`rebuilt`) est mise en conformité après sa
 * construction par le code de la route ; les autres reçoivent les opérations minimales du diff.
 */
export function sourceLaneCode(session, previous, rebuilt = false) {
  const commands = [];
  for (const source of session.sources) {
    const old = previous?.sources.find((s) => s.id === source.id);
    if (sourceNeedsRebuild(source, old, rebuilt)) {
      commands.push(sourceConvergeCode(session, source.id));
      continue;
    }
    const before = sourceLaneOf(previous, source.id),
      after = sourceLaneOf(session, source.id);
    if (before.revision === after.revision) continue;
    const code = sourceDiffCode(source.id, sourceFixedPlan(before), sourceFixedPlan(after));
    if (code) commands.push(code);
  }
  return commands.join('; ');
}

/** Ordre des inserts VST3 d'une source dont les étapes ont été réordonnées. */
export function laneVstOrderCode(session, previous) {
  const commands = [];
  for (const lane of session.lanes ?? []) {
    if (lane.kind !== 'source' || !lane.steps.some((s) => s.type === 'vst3')) continue;
    const old = previous?.lanes?.find((l) => l.id === lane.id);
    const order = (l) => l?.steps.map((s) => s.id);
    if (old && isDeepStrictEqual(order(old), order(lane))) continue;
    const blocks = vstSteps(lane.steps).flatMap((s) =>
      s.type === 'processing' && !s.custom
        ? [oneOf(SOURCE_GRAPH_ORDER, s.stage)]
        : ['vst3', 'selector', 'tap'].includes(s.type) ||
            (s.custom && !s.bypass) ||
            (s.type === 'splitter' && !s.bypass)
          ? [JSON.stringify(s.id)]
          : [],
    );
    commands.push(`if(~mxVstOrder.notNil) { ~mxVstOrder.(${sourceId(lane.sourceId)}, [${blocks.join(', ')}]) }`);
  }
  return commands.join('; ');
}

// === Sorties : opérations du plan de couloir (lot 2c du modèle couloir) ===

/** Réglages d'un nœud fixe de sortie -> noms de contrôles (préfixés par l'étage). */
function outputNodeControls(key, values) {
  return outputControls(key, values);
}

function outputLaneOf(session, output) {
  return session.lanes.find((l) => l.kind === 'output' && l.outputId === output);
}

/** Mise en conformité absolue des nœuds d'une sortie (démarrage, preset, rétablissement). */
export function outputConvergeCode(session, output) {
  const plan = outputFixedPlan(outputLaneOf(session, output));
  return applyCode('~mxOutputApply', oneOf(OUTPUTS, output, 'Sortie'), convergeOps(plan, outputNodeControls), plan);
}

/**
 * Code des nœuds de Master et Cue pour passer de `previous` à `session` : opérations minimales du diff,
 * ou mise en conformité si `previous` est absent ou si la session est reconstruite (`rebuilt`).
 */
export function outputLaneCode(session, previous, rebuilt = false) {
  const commands = [];
  for (const output of OUTPUTS) {
    if (rebuilt || !previous) {
      commands.push(outputConvergeCode(session, output));
      continue;
    }
    const before = outputLaneOf(previous, output),
      lane = outputLaneOf(session, output);
    if (before.revision === lane.revision) continue;
    const after = outputFixedPlan(lane);
    const ops = diffOps(outputFixedPlan(before), after, outputNodeControls);
    if (ops.length) commands.push(applyCode('~mxOutputApply', oneOf(OUTPUTS, output, 'Sortie'), ops, after));
  }
  return commands.join('; ');
}
