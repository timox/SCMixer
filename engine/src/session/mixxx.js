import { laneEffect, scDspSheets } from '../contract/sc-dsp.js';
import { addSource, emptySession, setOutputChannels } from './session-model.js';
import { fixedStep, materialize, ownerLane } from './session-lanes.js';
import { addLaneStep } from './lane-steps.js';

// Prépare un instantané indépendant. Seule l'application du modèle engage les routes.
export function mixxxSession(current) {
  let session = emptySession();
  session.nextSourceSeq = current.nextSourceSeq;
  for (const output of ['master', 'cue']) session = setOutputChannels(session, output, current.outputChannels[output]);
  session.outputDestinations = structuredClone(current.outputDestinations);
  for (let deck = 1; deck <= 4; deck++) {
    session = addSource(session, { name: 'Mixxx · Platine ' + deck, firstChannel: 2 * deck - 1, width: 2 }).session;
  }
  for (const source of session.sources) {
    const lane = ownerLane(session, 'source', source.id);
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
