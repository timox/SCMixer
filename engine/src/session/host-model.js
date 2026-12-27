import { z } from 'zod';
import { isDeepStrictEqual } from 'node:util';
import { ApiError, codes } from '../contract/errors.js';
import { processingLaneStepSchema } from '../contract/lanes.js';
import { ProcessingVariantSnapshot } from '../contract/schemas.js';
import { laneEffect } from '../contract/sc-dsp.js';
import { addLaneStep } from './lane-steps.js';

// Un circuit d'effet VST3 possède un couloir principal alimenté par l'hôte.
// Les étapes sont les mêmes instantanés que dans les couloirs SCMixer : ni source physique,
// ni Master/Cue artificiels. La largeur est celle des deux bus principaux.
const processing = processingLaneStepSchema(ProcessingVariantSnapshot);
export const HostContent = z
  .strictObject({
    deliveryTarget: z.literal('vst3'),
    lanes: z.tuple([
      z.strictObject({
        kind: z.literal('host'),
        id: z.literal('host-main'),
        name: z.string().min(1),
        revision: z.literal(1),
        width: z.union([z.literal(1), z.literal(2)]),
        steps: z.array(processing).min(1).max(256),
        destinations: z.tuple([]),
      }),
    ]),
  })
  .superRefine(({ lanes: [lane] }, ctx) => {
    const identities = new Set();
    for (const [i, step] of lane.steps.entries()) {
      const effect = laneEffect(step.variantId, 'vst3');
      if (
        identities.has(step.id) ||
        !effect ||
        step.variant?.id !== effect.id ||
        step.variant.def !== effect.def ||
        step.stage !== effect.stage ||
        step.model !== effect.model ||
        step.scope !== effect.scope ||
        !isDeepStrictEqual(step.settings, step.variant.settings) ||
        !step.custom ||
        step.channels ||
        step.inputFold
      ) {
        ctx.addIssue({
          code: 'custom',
          path: ['lanes', 0, 'steps', i],
          message: 'Traitement non admis dans le circuit VST3.',
        });
      }
      identities.add(step.id);
    }
  });

export function hostModel(width, effects) {
  const lane = { kind: 'host', id: 'host-main', name: 'Signal hôte', revision: 1, width, steps: [], destinations: [] };
  const content = { deliveryTarget: 'vst3', lanes: [lane] };
  for (const id of effects) {
    const variant = laneEffect(id, 'vst3');
    if (!variant) throw new ApiError('VALIDATION', codes.VALIDATION, 'DSP non admis pour VST3 : ' + id);
    // Même instanciation des étapes que dans les couloirs. Aucun calcul audio dans l'atelier.
    addLaneStep(
      content,
      lane,
      { type: 'processing', stage: variant.stage, after: lane.steps.at(-1)?.id },
      undefined,
      undefined,
      variant,
    );
  }
  return content;
}
