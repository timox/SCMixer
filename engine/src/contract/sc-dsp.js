// Reviewed, offline SC-DSP snapshot. Session files still pass through the variant grammar.
import catalog from './sc-dsp.json' with { type: 'json' };
import { defaultSourceProcessing, ProcessingVariantSnapshot } from './schemas.js';
import { variantDefName } from './variant-identity.js';
import { catalogCalls } from './dsp-calls.js';

function variant(effect) {
  // Reuse the channel-preserving ~mxPassDef envelope. The variant replaces the whole
  // expression, including the filter. No native LPF runs in series with the effect.
  const id = 'variant-' + effect.uuid;
  const formula = effect.expression.replace(/\binput\b/g, 'dry');
  const controls = effect.parameters.map(({ name, min, max, default: value }) => ({ name, min, max, default: value }));
  return ProcessingVariantSnapshot.parse({
    id,
    scope: 'source',
    stage: 'lp',
    model: 'LPF',
    native: false,
    name: 'SC-DSP - ' + effect.name,
    note: [
      effect.description,
      'SC-DSP ' + catalog.version,
      effect.id,
      effect.author,
      effect.license,
      effect.source,
    ].join(' · '),
    settings: { ...defaultSourceProcessing().lp, model: 'LPF', inserted: true, enabled: true },
    formula,
    controls,
    def: variantDefName(id, 'source', formula, controls),
  });
}

const entries = catalog.effects.map(variant);
export function laneEffects() {
  return entries.map(({ id, stage, name }) => ({ id, stage, name }));
}

export function laneEffect(id) {
  const match = entries.find((entry) => entry.id === id);
  return match && structuredClone(match);
}

export const scDspSheets = Object.fromEntries(
  entries.map((entry, i) => {
    const effect = catalog.effects[i];
    const functions = [
      {
        name: effect.name,
        parameters: [
          {
            name: 'input',
            access: 'signal',
            impact: 'Signal du couloir, un canal de sortie par canal reçu.',
            controls: [],
          },
          ...effect.parameters.map((p) => ({ name: p.name, access: 'direct', impact: p.help, controls: [p.name] })),
        ],
      },
    ];
    const calls = catalogCalls(Array.from(entry.formula.matchAll(/\b([A-Z]\w*\.ar)\(/g), (m) => ({ name: m[1] })));
    return [
      entry.def,
      {
        id: effect.id,
        name: effect.name,
        synthDef: entry.def,
        def: entry.def,
        summary: entry.note,
        label: entry.name,
        category: effect.category,
        parameters: effect.parameters,
        functions,
        calls,
        code: entry.formula,
      },
    ];
  }),
);
