import { catalogCalls } from '../contract/dsp-calls.js';
import { scDspSheets } from '../contract/sc-dsp.js';
import { formulaFunctions } from './formula-functions.js';

// Les expressions modifiées sont relues par la même grammaire que la SynthDef.
// Les informations calculées restent dans la réponse API, hors session et bibliothèque.
export function documentVariant(entry) {
  if (!entry.originEffectId && !entry.published) return entry;
  const origin = Object.values(scDspSheets).find((s) => s.variantId === entry.originEffectId);
  if (origin && origin.code === entry.formula) {
    return { ...entry, documentation: { functions: origin.functions, calls: origin.calls } };
  }
  const functions = formulaFunctions(entry);
  return { ...entry, documentation: { functions, calls: catalogCalls(functions) } };
}
