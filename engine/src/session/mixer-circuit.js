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
