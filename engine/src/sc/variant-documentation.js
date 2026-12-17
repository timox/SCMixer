import { catalogCalls, dspCallArguments } from '../contract/dsp-calls.js';
import { SYNTHDEF_CATALOG, argument } from '../contract/synthdef-catalog.js';
import { scDspSheets } from '../contract/sc-dsp.js';
import { visitFormula } from './variant-formula.js';

function methodName(method, receiver) {
  if (method.endsWith('.ar')) return method;
  if (['linlin', 'linexp', 'lincurve', 'clip', 'madd'].includes(method)) return 'UGen.' + method;
  if (method === 'pow' && /^\d/.test(receiver[0])) return 'SimpleNumber.pow';
  return 'AbstractFunction.' + method;
}

// Noms locaux utilisés par les enveloppes des variantes natives.
function nativeLinks(entry, tokens) {
  const model = SYNTHDEF_CATALOG[entry.scope][entry.stage].models.find((m) => m.id === entry.model);
  const links = {
    cutoff: ['freq', 'minHz', 'maxHz', 'floorHz'],
    threshold: ['thresholdDb'],
    below: ['slopeBelow'],
    above: ['slopeAbove'],
    attack: ['attackMs'],
    release: ['releaseMs'],
    dur: ['durMs'],
  };
  const fields = tokens.flatMap((token) => links[token] ?? [token.replace(/^\\/, '')]);
  return [...new Set(fields.filter((field) => model.gui.includes(field)))];
}

// Les expressions modifiées sont relues par la même grammaire que la SynthDef.
// Les informations calculées restent dans la réponse API, hors session et bibliothèque.
export function documentVariant(entry) {
  if (!entry.originEffectId && !entry.published) return entry;
  const origin = Object.values(scDspSheets).find((s) => s.variantId === entry.originEffectId);
  if (origin && origin.code === entry.formula) {
    return { ...entry, documentation: { functions: origin.functions, calls: origin.calls } };
  }
  const functions = [];
  const keys = (entry.controls ?? []).map((c) => c.name);
  visitFormula(entry, (method, values) => {
    const name = methodName(method, values[0]);
    const args = dspCallArguments(name);
    const names = method.endsWith('.ar') ? args : ['this', ...args];
    const parameters = names.map((key, i) => {
      const tokens = values[i];
      if (!tokens) return argument(key, 'fixed', 'Valeur par défaut de SuperCollider.');
      const controls = [...nativeLinks(entry, tokens), ...keys.filter((k) => tokens.includes(k))];
      const access = controls.length
        ? tokens.length === 1
          ? 'direct'
          : 'derived'
        : tokens.some((t) => /^[a-zA-Z]/.test(t))
          ? 'signal'
          : 'fixed';
      return argument(key, access, tokens.join(''), controls);
    });
    functions.push({ name, parameters });
  });
  return { ...entry, documentation: { functions, calls: catalogCalls(functions) } };
}
