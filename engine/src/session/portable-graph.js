import { fileURLToPath } from 'node:url';
import { createHash } from 'node:crypto';
import {
  filePlayerDefinition,
  filePreparationDefinition,
  portableFilePlayer,
  filePlayerGridFields,
} from '../contract/file-player.js';
import { nativeFaustEffect, nativeFaustFields, modulatedNativeFaust } from '../contract/faust-dsp.js';
import { portableLaneProgram } from '../sc/lane-splitters.js';
import { buildVariant } from '../sc/variant-code.js';
import { inputChannels } from './source-inputs.js';
import { ApiError } from '../contract/errors.js';
import { buildParameterCatalog } from '../contract/descriptors.js';
import { controlName } from '../contract/controls.js';
import { HOST_SIDECHAIN, reaches } from '../contract/lanes.js';
import scDsp from '../contract/sc-dsp.json' with { type: 'json' };

/*
 * Graphe de l'exécutable portable (experiments/qt-faust/portable) : les couloirs du modèle, leur programme
 * complet (étages fixes, étapes insérées, répartiteurs, sommes, sélecteurs) et leurs destinations, dans un
 * ordre de calcul sans boucle. Chaque traitement désigne une SynthDef de SCMixer ; le générateur la construit
 * avec la métadonnée mxPortable et FaustCollision la traduit. Les VST3 sont refusés ; les fichiers utilisent le composant natif FAUST.
 */

// Opérations calculées par l'exécuteur lui-même (copie, somme, choix A/B) ou sans effet sur le signal.
const EXECUTOR_OPS = new Set(['input', 'laneTap', 'laneSum', 'laneSelect', 'laneMeter', 'laneRecord']);
// Arguments lus à la création du UGen : constantes de la SynthDef portable (voir ~mxPortableValues).
const CREATION_ARGS = ['windowSize', 'limiterDurMs'];
// Arguments figés dans la SynthDef portable (FaustCollision) : ni commande ni valeur modifiable dans le portable.
const COMPILED_CONSTANTS = new Set(['windowSize', 'pitchDispersion', 'timeDispersion', 'durMs', 'limiterDurMs']);

const STRUCTURAL_FIELDS = {
  laneTone: [
    { key: 'frequency', type: 'number', label: 'Fréquence', min: 20, max: 20000, scale: 'log', unit: 'Hz' },
    { key: 'emitting', type: 'boolean', label: 'Émission' },
    { key: 'replace', type: 'boolean', label: 'Remplace le signal' },
  ],
  laneClip: [
    { key: 'thresholdDb', type: 'number', label: 'Seuil', min: -80, max: 0, unit: 'dB' },
    { key: 'soft', type: 'boolean', label: 'Écrêtage doux' },
    { key: 'startPct', type: 'number', label: 'Début de courbure', min: 0, max: 100, unit: '%' },
  ],
};
const STRUCTURAL_LABELS = { laneTone: 'Générateur de test', laneClip: 'Écrêteur' };
// Familles qui restent avec leur couloir : placement, branches et sorties.
const FIXED_FAMILIES = /^(band|output\.(?!mix$).*)$/;

let catalog;
// Famille d'une opération : clé stable des briques de la maquette (interface.dsp, constantes) et descripteurs
// (GET /api/parameters) de ses réglages. Les répartiteurs et raccords de phase n'ont aucun réglage.
function familyOf(op, variant) {
  catalog ??= buildParameterCatalog();
  if (op.kind === 'laneFile') {
    if (!op.inserted) {
      if (!op.faust?.id.startsWith('scmixer.file-source.')) return null;
      return {
        id: 'fileLink',
        label: 'Lecteur Link Audio',
        sheet: { scope: 'lane', stage: 'fileLink' },
        fields: filePlayerGridFields(),
      };
    }
    const entry = catalog.internalSynthDefs['mx_laneFile_{width}'];
    return {
      id: 'laneFile',
      label: entry.label,
      sheet: { scope: 'synthdef', stage: 'mx_laneFile_{width}' },
      // Play/Loop belong to FilePlayer; keep the existing insert mix controls.
      fields: entry.fields
        .filter((f) => ['replace', 'levelDb'].includes(f.key))
        .map((f) =>
          f.key === 'levelDb'
            ? {
                ...f,
                key: 'level',
                min: 10 ** (f.min / 20),
                max: 10 ** (f.max / 20),
                unit: undefined,
                display: { kind: 'db' },
              }
            : f,
        ),
    };
  }
  if (op.faust) {
    const effect = nativeFaustEffect(op.faust.id, op.faust.composition);
    return {
      id: effect.id,
      label: effect.name,
      fields: [...nativeFaustFields(effect), ...op.modulationFields],
      sheet: { scope: 'lane', stage: effect.id },
    };
  }
  if (variant) {
    const identity =
      variant.def.match(/^mx_(?:output_)?variant_([0-9a-f]+)_([0-9a-f]+)$/) ??
      variant.def.match(/^mx_variant_([0-9a-f]+)_([0-9a-f]+)_/);
    const hex = identity?.[1] ?? variant.def;
    // Fiche d'une variante SC-DSP : son effet dans le catalogue (même uuid que l'identifiant de la variante).
    const effect = scDsp.effects.find((e) => e.uuid.replaceAll('-', '') === hex);
    // Ne jamais grouper deux domaines de gain différents sous le même réglage figé.
    const gainMax = effect?.id === 'scmixer.volume' && variant.controls?.[0]?.max;
    const extended = gainMax && gainMax !== effect.parameters[0].max;
    return {
      id: 'variant.' + hex + (extended ? identity[2] : ''),
      label: (variant.name ?? 'Variante') + (extended ? ' · 0–' + gainMax + '×' : ''),
      fields: [],
      // Variante SC-DSP : sa fiche ; variante de l'utilisateur : la fiche de l'étage qu'elle remplace.
      sheet: effect ? { scope: 'lane', stage: effect.id } : { scope: variant.scope ?? 'source', stage: variant.stage },
    };
  }
  if (op.kind.startsWith('output') || ['compressor', 'limiter'].includes(op.kind)) {
    const stage = op.kind.startsWith('output') ? op.kind[6].toLowerCase() + op.kind.slice(7) : op.kind;
    const entry = catalog.output[stage];
    return {
      id: 'output.' + stage,
      label: entry?.label ?? stage,
      fields: entry?.fields ?? [],
      prefix: stage,
      sheet: { scope: 'output', stage },
    };
  }
  const structural = op.kind.replace('2x', '');
  if (STRUCTURAL_FIELDS[structural])
    return {
      id: structural,
      label: STRUCTURAL_LABELS[structural],
      fields: STRUCTURAL_FIELDS[structural],
      // Fiche de la SynthDef interne (dictionnaire : section Moteur).
      sheet: { scope: 'synthdef', stage: `mx_${op.kind}_{width}` },
    };
  if (op.kind === 'laneSplit' || op.kind === 'lanePhase') return null;
  const stage =
    op.kind === 'inputGain'
      ? 'input'
      : op.kind === 'dyn'
        ? 'bandCompressor'
        : op.kind.startsWith('hp')
          ? 'hp'
          : op.kind.startsWith('lp')
            ? 'lp'
            : op.kind;
  const entry = catalog.source[stage];
  if (stage === 'bandCompressor')
    return {
      id: stage,
      sheet: { scope: 'source', stage: 'bandCompressor/low' },
      label: entry?.label ?? stage,
      fields: ['low', 'mid', 'high', 'crossover'].flatMap((group) =>
        (catalog.source.bandCompressor[group]?.fields ?? []).map((f) => ({ ...f, prefixGroup: group, group })),
      ),
    };
  return { id: stage, label: entry?.label ?? stage, fields: entry?.fields ?? [], sheet: { scope: 'source', stage } };
}

// Réglages présentés par le portable pour une opération : nom du contrôle de la SynthDef, libellé, bornes,
// échelle et unité, d'après les descripteurs publiés par l'API. Les contrôles internes (mxFirst, mxCount) sont omis.
export function describe(op, family, variant) {
  const out = [];
  const add = (control, field) => {
    if (!(control in (op.args ?? {})) || field.type === 'string' || field.type === 'enum') return;
    if (COMPILED_CONSTANTS.has(control)) return;
    if (out.some((c) => c.control === control)) return;
    const prefixed = family.prefix ?? field.prefixGroup;
    const name = (key) => (prefixed ? controlName(true, prefixed, key) : key);
    out.push({
      control,
      label: field.label ?? field.key,
      type: field.type === 'boolean' ? 'boolean' : 'number',
      ...(field.type !== 'boolean' && { min: field.min, max: field.max }),
      ...(field.scale === 'log' && { log: true }),
      ...((field.unit || field.display?.unit) && { unit: field.unit ?? field.display.unit }),
      ...(field.display?.kind && { display: field.display.kind }),
      // Conversion d'affichage (descripteur de l'API) : contrôle donnant la plage ou bornes de la conversion.
      ...(field.display?.rangeField && { rangeControl: name(field.display.rangeField) }),
      ...(field.display?.minField && { minControl: name(field.display.minField) }),
      ...(field.display?.maxField && { maxControl: name(field.display.maxField) }),
      ...(field.display?.range && { range: field.display.range }),
      group: field.group ?? 'main',
    });
  };
  if (variant) {
    // Une variante ne présente que ses propres contrôles (mxVar0…) ; son état actif / contourné est celui de
    // l'étape, appliqué par l'exécuteur (réglage « active » de la famille).
    (variant.controls ?? []).forEach((c, i) =>
      add('mxVar' + i, { key: c.name, label: c.name, type: 'number', min: c.min, max: c.max }),
    );
    // Variante d'un étage fixe (filtre de source, compresseur ou limiteur de sortie) : l'étage n'est pas une étape
    // insérée, son état actif / contourné reste le réglage de l'enveloppe hôte (enabled, compressorBypass,
    // limiterEnabled…), présenté avec les contrôles de la variante.
    if (!op.inserted)
      for (const control of Object.keys(op.args ?? {}).filter((k) => /^(?:enabled|[a-z]+(?:Enabled|Bypass))$/.test(k)))
        add(control, {
          key: control,
          label: control.endsWith('Bypass') ? 'Contourné' : 'Actif',
          type: 'boolean',
          group: 'main',
        });
    return out;
  }
  for (const field of family.fields) {
    const prefixed = family.prefix ?? field.prefixGroup;
    add(prefixed ? controlName(true, prefixed, field.key) : field.key, field);
  }
  return out;
}

export function wetDryControls(wetPct) {
  catalog ??= buildParameterCatalog();
  return describe({ args: { wetPct } }, catalog.internalSynthDefs['mx_laneSum_{width}']);
}

const brickOf = (family, control) =>
  control.type === 'boolean'
    ? 'switch'
    : family === 'mix' && control.control === 'volume'
      ? 'fader'
      : family === 'output.mix' && control.control === 'mixVolume'
        ? 'fader'
        : 'knob';

/**
 * Familles de traitements du graphe, pour l'éditeur de briques (étape 1 de la maquette) : un réglage par contrôle
 * décrit, plus l'envoi Cue des sources (départ vers la sortie Cue, appliqué par l'exécuteur).
 */
export function graphCatalog(graph) {
  const families = new Map();
  for (const lane of graph.lanes)
    for (const op of lane.ops) {
      if (!op.family) continue;
      const entry = families.get(op.family) ?? { id: op.family, name: op.familyName, params: new Map() };
      for (const c of op.controls)
        entry.params.set(c.control, { key: op.family + '.' + c.control, name: c.label, brick: brickOf(op.family, c) });
      families.set(op.family, entry);
    }
  // Réglages appliqués par l'exécuteur : état actif / contourné d'une étape insérée, départ Cue d'une source,
  // sourdine d'une sortie.
  const inserted = new Set(graph.lanes.flatMap((l) => l.ops.filter((op) => op.inserted).map((op) => op.family)));
  for (const family of families.values())
    if (inserted.has(family.id))
      family.params = new Map([
        ['active', { key: family.id + '.active', name: 'Actif', brick: 'switch' }],
        ...family.params,
      ]);
  const mix = families.get('mix');
  const cue = graph.lanes.find((l) => l.outputId === 'cue');
  if (mix && cue && graph.lanes.some((l) => l.destinations.some((d) => d.lane === cue.id)))
    mix.params.set('cue', { key: 'mix.cue', name: 'Cue', brick: 'switch' });
  if (graph.lanes.some((l) => l.bands?.length))
    families.set('band', {
      id: 'band',
      name: 'Bandes et paires',
      params: new Map([['level', { key: 'band.level', name: 'Niveau', brick: 'fader' }]]),
    });
  const outputMix = families.get('output.mix');
  if (outputMix) outputMix.params.set('mute', { key: 'output.mix.mute', name: 'Muet', brick: 'switch' });
  return [...families.values()].map((f) => ({
    id: f.id,
    name: f.name,
    movable: !FIXED_FAMILIES.test(f.id),
    params: [...f.params.values()],
  }));
}

// Variante transportée par le JSON : formule et contrôles, jamais de code. Le générateur reconstruit le code
// avec buildVariant, qui valide la formule avec la grammaire des éditions utilisateur.
function portableVariant(variant, width) {
  buildVariant(variant, width);
  const { scope, stage, model, def, formula, controls, name } = variant;
  return { scope, stage, model, def, formula, controls, name };
}

const fail = (message) => {
  throw new ApiError('VALIDATION', 400, message);
};

function laneWidth(session, lane) {
  if (lane.kind === 'output') return 2;
  if (['bus', 'host', 'entry', 'exit'].includes(lane.kind)) return lane.width;
  return session.sources.find((s) => s.id === lane.sourceId)?.width ?? 2;
}

function synthDefName(op, width) {
  if (op.definition) return op.definition.replace('{width}', width);
  if (op.kind === 'mix') return `mx_mix_${width}`;
  return `mx_${op.kind}_${width}`;
}

// Ordre de calcul : un couloir après tous ceux qui lui envoient du signal (bus, sorties), sidechains compris.
function computeOrder(lanes) {
  const byId = new Map(lanes.map((l) => [l.id, l]));
  const after = new Map(lanes.map((l) => [l.id, new Set()]));
  for (const lane of lanes) {
    for (const d of lane.destinations) if (d.kind === 'lane' && byId.has(d.laneId)) after.get(d.laneId).add(lane.id);
    const key = lane.sidechainSourceId && lanes.find((l) => l.sourceId === lane.sidechainSourceId);
    if (key) after.get(lane.id).add(key.id);
  }
  const order = [];
  const state = new Map();
  const visit = (id) => {
    if (state.get(id) === 'done') return;
    if (state.get(id) === 'visiting')
      fail('Le routage du modèle forme une boucle : le portable ne peut pas l’ordonner.');
    state.set(id, 'visiting');
    for (const before of after.get(id)) visit(before);
    state.set(id, 'done');
    order.push(id);
  };
  for (const lane of lanes) visit(lane.id);
  return order;
}

// The editor may inspect a still-disconnected circuit. Compile only its DSP steps,
// with the same control descriptors and identities used for host automation.
export function circuitParameters(session, lane, all = false) {
  const steps = lane.steps.filter((s) => s.type === 'processing' || s.type === 'faust');
  if (!steps.length) return new Map();
  const variants = new Map(steps.map((s) => [s.id, s.variant]));
  const { ops } = portableLaneProgram({ ...lane, steps }, session);
  return new Map(
    ops.map((op) => {
      const variant = variants.get(op.id);
      const family = familyOf(op, variant);
      const controls = describe(op, family, variant).filter(
        (c) => (all && c.type === 'boolean') || (c.type === 'number' && Math.fround(c.min) < Math.fround(c.max)),
      );
      return [op.id, { name: family.label, controls, family: family.id, values: op.args }];
    }),
  );
}

// Shared branch identity and gain slot projection of the existing lane program.
export function portableBands(ops, session) {
  // Bandes et paires d'un répartiteur : bus de la branche et gain de sommation qui porte son niveau.
  const bands = [];
  ops.forEach((op, i) => {
    if (op.kind !== 'laneSum' || !op.bands) return;
    const prefix = op.id.replace(/#sum\d+$/, '');
    op.bands.forEach(([bandId, bus], k) => {
      const sum = k === 0 ? i : ops.findIndex((o) => o.id === `${prefix}#sum${k}`);
      const band = session.lanes.find((l) => l.id === bandId);
      bands.push({
        id: bandId,
        name: band?.name || bandId,
        bus,
        gain: { op: sum, control: k === 0 ? 'leftGain' : 'rightGain' },
      });
    });
  });
  return bands;
}

export const BAND_LEVEL_DOMAIN = { min: 0, max: 4 };
export function circuitBandParameters(content) {
  return content.lanes
    .filter((lane) => lane.kind !== 'band' && lane.steps.some((step) => step.type === 'splitter'))
    .flatMap((lane) => {
      const { ops } = portableLaneProgram(lane, content);
      return portableBands(ops, content).map((band) => ({
        instanceId: band.id,
        parameterId: '@level',
        label: 'Niveau de la branche',
        type: 'number',
        ...BAND_LEVEL_DOMAIN,
        value: ops[band.gain.op].args[band.gain.control],
      }));
    });
}

/** Graphe portable d'un modèle enregistré. `problems` liste chaque étape refusée avec son couloir. */
export function portableGraph(session) {
  const problems = [];
  const lanes = session.lanes.filter((l) => l.kind !== 'band');
  const circuitInput = lanes.find((l) => l.kind === 'entry');
  const newHost = session.deliveryTarget === 'vst3' && circuitInput;
  if (circuitInput) {
    for (const lane of lanes.filter((l) => l.kind === 'exit'))
      if (!reaches(lanes, circuitInput.id, lane.id)) problems.push(`« ${lane.name} » · sortie non raccordée.`);
    if (problems.length) return { problems };
  }
  const defs = [];
  const defIndex = new Map();
  const variants = new Map();
  const links = new Map();
  const collect = (steps) => {
    for (const step of steps) {
      if (step.variant) variants.set(step.variant.def, step.variant);
      if (step.parameterLinks) links.set(step.id, step.parameterLinks);
      if (step.type === 'splitter')
        for (const b of step.bands) collect(session.lanes.find((l) => l.id === b.laneId)?.steps ?? []);
    }
  };
  for (const lane of session.lanes) collect(lane.steps);
  const useDef = (name, fixed, width, variant, faust) => {
    const key = name + JSON.stringify(faust ? [width, faust] : fixed);
    if (!defIndex.has(key)) {
      defIndex.set(key, defs.length);
      defs.push({
        name,
        width,
        ...(Object.keys(fixed).length && { fixed }),
        ...(variant && { variant: portableVariant(variant, width) }),
        ...(faust && { faust }),
      });
    }
    return defIndex.get(key);
  };
  const result = [];
  const usedInputs = new Map();
  const usedOutputs = new Map();
  for (const lane of lanes) {
    const label = lane.name || lane.id;
    const width = laneWidth(session, lane);
    // Limite du générateur et de l'exécuteur (profile_data.py, portableSynthDefScript) : 16 voies par couloir.
    if (width > 16) problems.push(`« ${label} » · ${width} voies : le portable accepte 16 voies au plus par couloir.`);
    if (lane.solo)
      problems.push(`« ${label} » · Solo non pris en charge. Retirez le solo avant de sauvegarder le modèle.`);
    let program;
    try {
      program = portableLaneProgram(lane, session);
    } catch (error) {
      problems.push(`« ${label} » · ${error.message}`);
      continue;
    }
    const physicalChain = lane.kind === 'host' && session.deliveryTarget === 'standalone';
    if (physicalChain) program.ops.unshift({ kind: 'input', id: 'physical-input', bus: 0, args: { mul: 1, add: 0 } });
    const ops = program.ops.map((op) => {
      if (op.kind === 'laneSum' && op.args.wetPct !== undefined) {
        const stage = 'mx_laneSum_{width}';
        return {
          ...op,
          family: 'wetDry',
          familyName: 'Wet/Dry',
          sheet: { scope: 'synthdef', stage },
          controls: wetDryControls(op.args.wetPct),
        };
      }
      if (EXECUTOR_OPS.has(op.kind)) return op;
      // Fréquence de coupure des répartiteurs et raccords : un contrôle de leur SynthDef.
      const args = { ...(op.args ?? {}), ...('hz' in op && { hz: op.hz }) };
      const fixed = Object.fromEntries(CREATION_ARGS.filter((k) => k in args).map((k) => [k, args[k]]));
      if (newHost && op.kind === HOST_SIDECHAIN.stage) fixed.sidechainWidth = circuitInput.width;
      if (op.kind === 'laneFile') {
        const linked = !op.inserted && session.sources.find((source) => op.id === source.id + '#file')?.file?.link;
        const reader = filePlayerDefinition(width, linked ? 'source' : 'player');
        const preparation = filePreparationDefinition();
        useDef(preparation.id, {}, 1, undefined, {
          id: preparation.id,
          sourceSha256: preparation.descriptor.sourceSha256,
        });
        op.faust = { id: reader.id, sourceSha256: reader.descriptor.sourceSha256 };
        if (linked) {
          delete args.replace;
          delete args.level;
          for (const p of reader.descriptor.parameters) if (p.id.startsWith('grid')) args[p.id] = p.default;
        }
      }
      const name = op.faust?.id ?? synthDefName(op, width);
      for (const [key, value] of Object.entries(args)) if (typeof value === 'boolean') args[key] = Number(value);
      const variant = op.definition && variants.get(op.definition);
      const family = familyOf(op, variant);
      const { faust, modulationFields: _modulationFields, ...operation } = op;
      const native =
        newHost && faust?.modulation?.some((m) => m.source === 'envelope')
          ? { ...faust, auxWidth: circuitInput.width }
          : faust;
      return {
        ...operation,
        ...(links.has(op.id) && { parameterLinks: links.get(op.id) }),
        args,
        // Les SynthDefs de sortie sont stéréo, même insérées dans un couloir plus large (deux premières voies).
        def: useDef(name, fixed, /^mx_output_/.test(name) ? 2 : width, variant, native),
        ...(family && {
          family: family.id,
          familyName: family.label,
          ...(family.sheet && { sheet: family.sheet }),
          controls: describe({ ...op, args }, family, variant),
        }),
      };
    });
    const bands = portableBands(ops, session);
    const entry = {
      id: lane.id,
      name: label,
      kind: ['host', 'entry'].includes(lane.kind) ? 'source' : lane.kind === 'exit' ? 'output' : lane.kind,
      width,
      ...(lane.sourceId && { sourceId: lane.sourceId }),
      ...(lane.outputId && { outputId: lane.outputId }),
      ...(lane.mute && { mute: true }),
      busCount: program.busCount,
      ops,
      ...(bands.length && { bands }),
      destinations: lane.destinations.map((d) =>
        d.kind === 'lane'
          ? { lane: d.laneId, levelDb: d.levelDb, mute: d.mute, ...(d.channelMap && { channelMap: d.channelMap }) }
          : { physical: d.firstChannel, width: d.width, levelDb: d.levelDb ?? 0, mute: !!d.mute },
      ),
    };
    if (physicalChain) {
      entry.inputs = Array.from({ length: width }, (_, i) => i + 1);
      entry.destinations.push({ physical: 1, width, levelDb: 0, mute: false });
    }
    if (lane.kind === 'source' || (lane.kind === 'entry' && session.deliveryTarget === 'standalone')) {
      const source = session.sources.find((s) => s.id === lane.sourceId);
      // Une source fichier n'a pas d'entrée physique. Le fichier se choisit dans le portable : son chemin reste sur ce poste.
      if (source?.file) entry.file = { loop: source.file.loop, ...(source.file.link && { link: true }) };
      entry.inputs = source && !source.file ? inputChannels(source) : [];
      // Chaque source du portable a son port d’entrée (DevicePanel) : deux sources ne partagent aucun canal physique.
      const shared = entry.inputs.filter((c) => usedInputs.has(c));
      if (shared.length)
        problems.push(
          `« ${label} » · entrées ${shared.join(', ')} déjà prises par « ${usedInputs.get(shared[0])} » : le portable n’accepte pas deux sources sur les mêmes canaux.`,
        );
      for (const c of entry.inputs) if (!usedInputs.has(c)) usedInputs.set(c, label);
      if (lane.sidechainSourceId)
        entry.sidechain = session.lanes.find((l) => l.sourceId === lane.sidechainSourceId)?.id ?? null;
    }
    if (lane.kind === 'exit' && session.deliveryTarget === 'standalone')
      entry.destinations.push({ physical: lane.firstChannel, width: lane.width, levelDb: 0, mute: false });
    if (lane.kind === 'output') entry.physical = session.outputChannels?.[lane.outputId];
    // Chaque sortie physique est un port du portable (DevicePanel) : deux destinations n’écrivent pas les mêmes canaux.
    for (const d of entry.destinations) {
      if (d.physical === undefined) continue;
      const channels = Array.from({ length: d.width }, (_, i) => d.physical + i);
      const shared = channels.filter((c) => usedOutputs.has(c));
      if (shared.length)
        problems.push(
          `« ${label} » · sorties ${shared.join(', ')} déjà prises par « ${usedOutputs.get(shared[0])} » : le portable n’accepte pas deux destinations sur les mêmes canaux.`,
        );
      for (const c of channels) if (!usedOutputs.has(c)) usedOutputs.set(c, label);
    }
    result.push(entry);
  }
  if (problems.length) return { problems };
  if (links.size) {
    // A bypassed splitter can omit entire branches from the portable program.
    const active = new Set(result.flatMap((l) => l.ops.map((o) => o.id)));
    for (const [target, list] of links) {
      if (!active.has(target) || list.some((l) => !active.has(l.sourceStep)))
        return { problems: ['Une liaison de réglages dépend d’une étape absente du graphe exporté.'] };
    }
  }
  const circuitOutput = lanes.find((l) => l.kind === 'exit');
  const host = session.deliveryTarget === 'vst3' && !circuitInput && lanes[0];
  if (newHost) {
    // One host switch for every detector, independent of the effects in the circuit.
    result
      .find((lane) => lane.id === circuitInput.id)
      .ops.push({
        id: circuitInput.id + '-sidechain',
        kind: 'sidechain',
        bus: 0,
        family: 'sidechain',
        familyName: 'Sidechain',
        sheet: { scope: 'synthdef', stage: 'mx_audition_key' },
        inserted: true,
        bypass: false,
        controls: [],
        args: {},
      });
  }

  return {
    format: 'scmixer.graph.v1',
    order: computeOrder(lanes),
    lanes: result,
    defs,
    ...(newHost && {
      host: {
        input: { lane: circuitInput.id, width: circuitInput.width },
        output: { lane: circuitOutput.id, width: circuitOutput.width },
        sidechain: { lane: circuitInput.id, width: circuitInput.width },
      },
    }),
    ...(host && {
      host: {
        input: { lane: host.id, width: host.width },
        output: { lane: host.id, width: host.width },
        ...(result[0].ops.some(
          (op) =>
            op.kind === HOST_SIDECHAIN.stage || defs[op.def]?.faust?.modulation?.some((m) => m.source === 'envelope'),
        ) && {
          sidechain: { lane: host.id, width: HOST_SIDECHAIN.width },
        }),
      },
    }),
  };
}

const NATIVE_DEF = /^mx_(?:[A-Za-z][A-Za-z0-9]*_(?:[1-9]|1[0-6])|output_[A-Za-z]+)$/;
const sc = (value) => JSON.stringify(value);

/**
 * Script sclang qui construit les SynthDefs portables : graph.scd chargé tel quel, puis chaque SynthDef reconstruite
 * avec les métadonnées mxPortable et mxOfflineResponse (télémétrie retirée). Les constantes de création passent par
 * ~mxPortableValues. Écrit pour chaque SynthDef son .scsyndef et la liste de ses contrôles avec leur défaut.
 * `playedDir` : dossier des SynthDefs d'un portable piloté par SuperCollider. Mêmes fonctions, avec leurs bus, sans
 * télémétrie, plus les opérations des couloirs de largeur `laneWidths` et l'analyseur des sondes.
 */
export function portableSynthDefScript(defs, outDir, playedDir, laneWidths = [], emitNative) {
  if (!Array.isArray(defs) || defs.length > 512) fail('Liste de SynthDefs portables invalide.');
  // Barres obliques : chemin identique sous Windows et Linux dans une chaîne sclang.
  const engineDir = fileURLToPath(new URL('../../sc/', import.meta.url)).replaceAll('\\', '/');
  outDir = String(outDir).replaceAll('\\', '/');
  if (playedDir) playedDir = String(playedDir).replaceAll('\\', '/');
  const lines = [
    '(',
    `var dir = ${sc(engineDir)}, out = ${sc(outDir)};`,
    'var natives = IdentityDictionary.new, write, played;',
    'try {',
    '~mxPortableValues = ();',
    '(dir +/+ "graph.scd").load;',
    'played = { |name, def|',
    playedDir
      ? `  File.use(${sc(playedDir)} +/+ name ++ ".scsyndef", "wb", { |f| f.write(SynthDef(name.asSymbol, def.func, metadata: (mxOfflineResponse: true, mxPlayed: true)).asBytes) });`
      : '  nil',
    '};',
    'write = { |index, def, values|',
    '  var portable;',
    '  ~mxPortableValues = values;',
    '  portable = SynthDef(("d" ++ index).asSymbol, def.func, metadata: (mxPortable: true, mxOfflineResponse: true));',
    '  File.use(out +/+ "d" ++ index ++ ".scsyndef", "wb", { |f| f.write(portable.asBytes) });',
    '  File.use(out +/+ "d" ++ index ++ ".controls", "w", { |f|',
    '    portable.allControlNames.do { |c| f.write(c.name.asString ++ " " ++ c.defaultValue.asArray.first.asString ++ "\\n") } });',
    '  played.("s" ++ index, def);',
    '};',
  ];
  const sourceKinds = new Map();
  const outputNames = new Set();
  const laneNames = new Set();
  const playedWidths = new Set(playedDir ? laneWidths : []);
  defs.forEach((d, index) => {
    if (!d || typeof d.name !== 'string' || !Number.isInteger(d.width) || d.width < 1 || d.width > 16)
      fail('SynthDef portable invalide.');
    if (d.faust) {
      const effect = d.faust.id.startsWith('scmixer.file-')
        ? portableFilePlayer(d.faust.id)
        : nativeFaustEffect(d.faust.id, d.faust.composition);
      if (
        !effect ||
        d.name !== effect.id ||
        d.variant ||
        d.fixed ||
        Object.keys(d.faust).some(
          (key) => !['id', 'sourceSha256', 'modulation', 'auxWidth', 'composition'].includes(key),
        ) ||
        (d.faust.id.startsWith('scmixer.file-') &&
          (d.faust.modulation !== undefined || d.faust.composition !== undefined)) ||
        (d.faust.auxWidth !== undefined && d.faust.auxWidth !== 2) ||
        (effect.descriptor.purpose === 'filePreparation'
          ? 2 * d.width
          : effect.descriptor.purpose === 'fileSource'
            ? 0
            : d.width) !== effect.descriptor.inputs ||
        d.width !== effect.descriptor.outputs ||
        d.faust.sourceSha256 !== effect.descriptor.sourceSha256 ||
        createHash('sha256').update(effect.source, 'utf8').digest('hex') !== effect.descriptor.sourceSha256
      )
        fail('Référence Faust native invalide : ' + d.name);
      if (playedDir || !emitNative) fail('Le DSP Faust natif exige une fabrication Faust : ' + d.name);
      const compiled = modulatedNativeFaust(effect, d.faust.modulation, d.faust.auxWidth);
      if (!compiled) fail('Modulation Faust native invalide : ' + d.name);
      emitNative(index, compiled);
      return;
    }
    if (!d.variant) {
      if (!NATIVE_DEF.test(d.name)) fail('Nom de SynthDef portable inconnu : ' + d.name);
      if (!d.name.startsWith('mx_output_') && !d.name.endsWith('_' + d.width))
        fail('Largeur incohérente de SynthDef : ' + d.name);
      if (d.name.startsWith('mx_lane')) laneNames.add(d.name);
      else if (d.name.startsWith('mx_output_')) outputNames.add(d.name);
      else {
        if (!sourceKinds.has(d.width)) sourceKinds.set(d.width, new Set());
        sourceKinds.get(d.width).add(d.name.slice(3, -(String(d.width).length + 1)));
      }
    }
  });
  for (const [w, kinds] of sourceKinds) {
    lines.push(
      `~mxSourceFactoriesFor.(${w}, [${[...kinds].map(sc).join(',')}]).do { |entry| natives[entry[0]] = entry[1].value };`,
    );
  }
  for (const w of playedWidths) {
    if (!Number.isInteger(w) || w < 1 || w > 16) fail('Largeur de couloir portable invalide.');
    for (const kind of ['laneTap', 'laneSum', 'laneSelect']) laneNames.add(`mx_${kind}_${w}`);
  }
  // Catalogue unique : ne construire que les opérations de couloir utilisées, y compris les sondes jouées.
  for (const w of new Set([...laneNames].map((name) => Number(name.split('_').at(-1))))) {
    const kinds = [...laneNames].filter((name) => name.endsWith('_' + w));
    lines.push(
      `~mxLaneFactories.(${w}).do { |entry| var name = ~mxDefName.(entry[0],${w}); if([${kinds.map((name) => '\\' + name).join(', ')}].includes(name)) { natives[name] = entry[1].value } };`,
    );
    for (const [kind, twice] of [
      ['laneClip', false],
      ['laneClip2x', true],
    ]) {
      const name = `mx_${kind}_${w}`;
      if (laneNames.has(name)) lines.push(`natives[\\${name}] = ~mxLaneClipDef.(${w}, ${twice});`);
    }
  }
  if (outputNames.size)
    lines.push(
      `~mxOutputFactoriesFor.(false, [${[...outputNames].map((name) => '\\' + name).join(', ')}]).do { |entry| natives[entry[0]] = entry[1].value };`,
    );
  defs.forEach((d, index) => {
    if (d.faust) return;
    if (
      d.fixed?.sidechainWidth !== undefined &&
      (d.variant || d.name !== 'mx_inputCompressor_' + d.width || d.fixed.sidechainWidth !== 2)
    )
      fail('Largeur auxiliaire du compresseur invalide.');
    const values = toValues(d.fixed);
    if (d.variant) {
      const code = buildVariant(d.variant, d.width);
      lines.push(`write.(${index}, ${code}, ${values});`);
    } else {
      lines.push(
        `if(natives[\\${d.name}].isNil) { Error(${sc('SynthDef inconnue : ' + d.name)}).throw };`,
        `write.(${index}, natives[\\${d.name}], ${values});`,
      );
    }
  });
  if (playedDir) {
    // Opérations que l'exécuteur C++ calcule lui-même : ici, les SynthDefs du moteur.
    for (const w of playedWidths)
      for (const kind of ['laneTap', 'laneSum', 'laneSelect']) {
        const name = `mx_${kind}_${w}`;
        lines.push(`played.(${sc(name)}, natives[\\${name}]);`);
      }
    // Mêmes tiers d'octave et même rythme que les sondes du portable compilé (Probe.h, Audio.cpp).
    lines.push(
      'played.("mx_laneSpectrum_2", ~mxLaneSpectrumDef.(2, Array.fill(31, { |i| 1000 * (2 ** ((i - 17) / 3)) }), 15, 48000, 64));',
    );
  }
  lines.push('0.exit;', '} { |error| error.reportError; 1.exit };', ')', '');
  return lines.join('\n');
}

function toValues(fixed = {}) {
  const pairs = Object.entries(fixed).map(([key, value]) => {
    if (
      (!CREATION_ARGS.includes(key) && key !== 'sidechainWidth') ||
      typeof value !== 'number' ||
      !Number.isFinite(value)
    )
      fail('Constante de création invalide : ' + key);
    return `${key}: ${value}`;
  });
  return '(' + pairs.join(', ') + ')';
}
