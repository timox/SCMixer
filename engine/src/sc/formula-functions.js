import { dspCallArguments } from '../contract/dsp-calls.js';
import { SYNTHDEF_CATALOG, argument } from '../contract/synthdef-catalog.js';
import { visitFormula } from './variant-formula.js';

function methodName(method, receiver) {
  if (method.endsWith('.ar')) return method;
  if (['linlin', 'linexp', 'lincurve', 'clip', 'madd', 'lag'].includes(method)) return 'UGen.' + method;
  if (method === 'pow' && /^\d/.test(receiver[0])) return 'SimpleNumber.pow';
  if (method === 'series') return 'SimpleNumber.series';
  if (method === 'asArray') return 'Object.asArray';
  if (['size', 'mean'].includes(method)) return 'Collection.' + method;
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
  // Réglage qui n’entre dans aucun appel : il agit par l’arithmétique de la formule (mélange sec/traité,
  // largeur M/S). La fiche le relie à l’opérateur, comme le fait SuperCollider avec BinaryOpUGen.
  const linked = new Set(functions.flatMap((f) => f.parameters.flatMap((a) => a.controls ?? [])));
  for (const key of keys.filter((k) => !linked.has(k)))
    functions.push({
      name: 'AbstractFunction.*',
      parameters: [
        argument('this', 'signal', 'Signal ou terme de la formule.'),
        argument('function', 'derived', 'Coefficient calculé par la formule à partir du réglage.', [key]),
        argument('adverb', 'fixed', 'Valeur par défaut de SuperCollider.'),
      ],
    });
  return functions;
}
