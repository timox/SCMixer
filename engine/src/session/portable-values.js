/*
 * Valeurs figées par la maquette (interface.values) : une par réglage constant, dans l'unité du contrôle de la
 * SynthDef. Le modèle garde les siennes ; l'export remplace celles du graphe, sur toutes les tranches.
 */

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
      add('band.level', { min: 0, max: 4 }, (v) => (lane.ops[gain.op].args[gain.control] = v));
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
