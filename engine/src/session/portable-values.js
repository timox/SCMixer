import { EQ_POINT_SHAPES } from '../contract/schemas.js';
import { BAND_LEVEL_DOMAIN } from './portable-graph.js';

/*
 * Valeurs figées par la maquette (interface.values) : une par réglage constant, dans l'unité du contrôle de la
 * SynthDef. Le modèle garde les siennes ; l'export remplace celles du graphe, sur toutes les tranches.
 */

// Règles entre réglages d'un même traitement (contract/schemas.js) : le modèle les respecte, une valeur figée pourrait
// les rompre. Les noms sont ceux des contrôles, avec ou sans le préfixe de leur étage.
const ASCENDING = [
  ['lowMidFreq', 'midHighFreq'],
  ['minHz', 'maxHz'],
  ['lo', 'hi'],
];

/** Motif du conflit entre deux réglages d'une même étape, ou null. */
export function graphConflict(graph) {
  for (const { args = {} } of graph.lanes.flatMap((lane) => lane.ops)) {
    for (const [low, high] of ASCENDING)
      for (const [from, to] of [
        [low, high],
        [low[0].toUpperCase() + low.slice(1), high[0].toUpperCase() + high.slice(1)],
      ])
        for (const key of Object.keys(args)) {
          const prefix = key.slice(0, -from.length);
          // Sans préfixe, le nom commence par une minuscule ; avec lui, par une majuscule.
          if (!key.endsWith(from) || (from === low) !== (prefix === '')) continue;
          if (args[key] >= args[prefix + to]) return `${key} doit rester inférieur à ${prefix + to}`;
        }
    for (const key of Object.keys(args).filter((name) => name.endsWith('Notch'))) {
      const band = key.slice(0, -'Notch'.length);
      const shapes = EQ_POINT_SHAPES.filter((shape) => args[band + shape]);
      if (shapes.length > 1) return `${band} a deux formes, ${shapes[0]} et ${shapes[1]} : gardez-en une`;
    }
  }
  return null;
}

/** Réglages du graphe par clé du catalogue : bornes et endroits où leur valeur s'écrit. */
export function portableSettings(graph) {
  const settings = new Map();
  const add = (key, range, write) => {
    const entry = settings.get(key) ?? { ...range, writes: [] };
    entry.writes.push(write);
    settings.set(key, entry);
  };
  const toggle = { boolean: true, min: 0, max: 1 };
  const cue = graph.lanes.find((lane) => lane.outputId === 'cue');
  for (const lane of graph.lanes) {
    const muted = (on) => {
      if (on) lane.mute = true;
      else delete lane.mute;
    };
    for (const op of lane.ops) {
      if (!op.family) continue;
      if (op.inserted) add(op.family + '.active', toggle, (v) => (op.bypass = !v));
      for (const { control, type, min, max } of op.controls)
        if (!(op.inserted && control === 'active'))
          add(op.family + '.' + control, type === 'boolean' ? toggle : { min, max }, (v) => (op.args[control] = v));
      // La sourdine du Mix porte aussi celle du couloir ; une sortie n'a que celle de son couloir.
      if (op.family === 'mix' || op.family === 'output.mix') add(op.family + '.mute', toggle, muted);
    }
    if (lane.kind === 'source' && cue)
      for (const send of lane.destinations) if (send.lane === cue.id) add('mix.cue', toggle, (v) => (send.mute = !v));
    for (const { gain } of lane.bands ?? [])
      add('band.level', BAND_LEVEL_DOMAIN, (v) => (lane.ops[gain.op].args[gain.control] = v));
  }
  return settings;
}

/** Motif du refus d'une valeur, ou null. */
export function valueProblem(setting, value) {
  if (setting.boolean) return value === 0 || value === 1 ? null : '0 ou 1 attendu';
  // Le client calcule en simple précision : une borne convertie peut la dépasser d'un arrondi.
  const slack = 1e-6 * Math.max(1, Math.abs(setting.min), Math.abs(setting.max));
  return value >= setting.min - slack && value <= setting.max + slack ? null : `de ${setting.min} à ${setting.max}`;
}

/** Graphe compilé : une copie du modèle avec les valeurs figées de la maquette. */
export function graphWithValues(graph, values = {}) {
  if (!Object.keys(values).length) return graph;
  const next = structuredClone(graph);
  const settings = portableSettings(next);
  for (const [key, value] of Object.entries(values)) {
    const setting = settings.get(key);
    const bounded = Math.min(setting.max, Math.max(setting.min, value));
    for (const write of setting.writes) write(bounded);
  }
  return next;
}
