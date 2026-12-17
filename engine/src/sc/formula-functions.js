import { dspCallArguments } from '../contract/dsp-calls.js';
import { SYNTHDEF_CATALOG, argument } from '../contract/synthdef-catalog.js';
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

export function formulaFunctions(entry) {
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
  return functions;
}
