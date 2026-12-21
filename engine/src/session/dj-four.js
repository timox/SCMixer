import { laneEffect, scDspSheets } from '../contract/sc-dsp.js';
import { ApiError } from '../contract/errors.js';
import { addSource, emptySession, removeSource, setOutputChannels } from './session-model.js';
import { fixedStep, materialize, ownerLane } from './session-lanes.js';
import { addLaneStep } from './lane-steps.js';

// Prépare un instantané indépendant. Seule l'application du modèle engage les routes.
export function fourStereoSession(current) {
  let session = emptySession();
  session.nextSourceSeq = current.nextSourceSeq;
  for (const output of ['master', 'cue']) session = setOutputChannels(session, output, current.outputChannels[output]);
  session.outputDestinations = structuredClone(current.outputDestinations);
  return addStrips(
    session,
    Array.from({ length: 4 }, (_, i) => ({ first: 2 * i + 1, width: 2 })),
  );
}

// Le modèle est une copie. Les entrées restent dans l’ordre choisi par le musicien.
export function pairStripsSession(current, sourceId) {
  const source = current.sources.find((s) => s.id === sourceId);
  if (!source || source.inputs.length < 2 || source.inputs.some((input) => input.width !== 2))
    throw new ApiError('VALIDATION', 400, 'Choisissez une source avec plusieurs paires stéréo.');
  if (current.lanes.some((l) => l.sidechainSourceId === sourceId && l.sourceId !== sourceId))
    throw new ApiError(
      'VALIDATION',
      400,
      'Une autre tranche utilise cette source en sidechain. Réaffectez cette écoute avant la séparation.',
    );
  return addStrips(removeSource(current, sourceId), source.inputs);
}

function addStrips(session, inputs) {
  for (const [index, input] of inputs.entries()) {
    const { first, width, name, feed } = input;
    const result = addSource(session, {
      name: name || 'Platine ' + (index + 1),
      inputs: [{ first, width, name, feed }],
    });
    session = result.session;
    const lane = ownerLane(session, 'source', session.sources.at(-1).id);
    let after = fixedStep(lane, 'input').id;
    for (const id of ['scmixer.djeq', 'scmixer.djvcf']) {
      const variant = laneEffect(Object.values(scDspSheets).find((sheet) => sheet.id === id).variantId);
      const step = addLaneStep(
        session,
        lane,
        { type: 'processing', stage: variant.stage, after },
        undefined,
        null,
        variant,
      );
      step.bypass = id === 'scmixer.djvcf';
      after = step.id;
    }
  }
  return materialize(session);
}
