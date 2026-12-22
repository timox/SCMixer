import { STAGE_LABELS } from '../contract/descriptors.js';

export function mixerStepLabel(step, kind) {
  return (
    step.variant?.name ||
    step.plugin?.name ||
    STAGE_LABELS[kind]?.[step.stage] ||
    STAGE_LABELS.source[step.stage] ||
    step.stage ||
    { splitter: 'Répartiteur', sum: 'Somme', selector: 'Sélecteur' }[step.type] ||
    step.type
  );
}

export const mixerSteps = (steps) => steps.filter((step) => !step.bypass || step.custom || step.variant);

/** Read stereo strips from their physical input through the route actually saved in the session. */
export function mixerCircuit({ sources, lanes }) {
  const columns = [];
  const common = [];
  const byId = new Map(lanes.map((lane) => [lane.id, lane]));
  const owners = new Map(lanes.filter((lane) => lane.kind === 'source').map((lane) => [lane.sourceId, lane]));
  const problems = [];
  for (const source of sources) {
    const owner = owners.get(source.id);
    if (!owner) {
      problems.push(`Couloir absent pour « ${source.name || source.id} ».`);
      continue;
    }
    const splitIndex = owner.steps.findIndex((step) => step.type === 'splitter' && step.mode === 'pairs');
    if (splitIndex < 0) {
      if (source.file || source.inputs.length !== 1 || source.inputs[0].width !== 2 || source.inputs[0].feed) {
        problems.push(`« ${owner.name} » · Définissez une paire stéréo physique ou séparez les paires dans Entrée.`);
        continue;
      }
      columns.push({ source, owner, lane: owner, input: source.inputs[0], steps: owner.steps });
      continue;
    }
    const split = owner.steps[splitIndex];
    const sumIndex = owner.steps.findIndex((step) => step.type === 'sum' && step.splitterId === split.id);
    if (sumIndex <= splitIndex || split.bands.length !== source.inputs.length) {
      problems.push(`« ${owner.name} » · Séparateur et somme incohérents avec les paires d’entrée.`);
      continue;
    }
    const group = {
      owner,
      before: owner.steps.slice(0, splitIndex),
      after: owner.steps.slice(sumIndex + 1),
      gain: split.pairGain === 'average' ? 1 / split.bands.length : 1,
    };
    common.push(group);
    for (const [index, band] of split.bands.entries()) {
      const input = source.inputs[index];
      const lane = byId.get(band.laneId);
      if (!lane || lane.splitterId !== split.id || !input || input.width !== 2 || input.feed) {
        problems.push(`« ${owner.name} » · Tranche ${index + 1} sans paire stéréo physique valide.`);
        continue;
      }
      columns.push({ source, owner, lane, input, steps: lane.steps, group });
    }
  }
  if (!columns.length && !problems.length) problems.push('Ajoutez au moins une tranche stéréo.');
  for (const lane of lanes.filter((lane) => lane.kind === 'bus'))
    problems.push(`« ${lane.name} » · Les couloirs de transit demandent un moteur portable compatible.`);
  return { columns, common, problems };
}

export function previewCircuit(circuit, lanes, portableTag) {
  const chain = (steps, kind, scope) =>
    mixerSteps(steps).map((step) => ({
      label: mixerStepLabel(step, kind),
      bypass: step.bypass,
      portableTag: portableTag(step, scope) ?? null,
    }));
  return {
    columns: circuit.columns.map(({ lane, input, group, steps }) => ({
      name: group ? `Entrées ${input.first}–${input.first + 1}` : lane.name,
      first: input.first,
      steps: chain(steps, lane.kind, 'input'),
    })),
    common: circuit.common.map((group) => ({
      name: group.owner.name,
      before: chain(group.before, 'source'),
      after: chain(group.after, 'source'),
      gain: group.gain,
    })),
    outputs: lanes
      .filter((lane) => lane.kind === 'output')
      .map((lane) => ({
        name: lane.name,
        steps: chain(lane.steps, lane.kind, 'output'),
      })),
  };
}
