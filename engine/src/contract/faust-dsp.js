import catalog from './faust-dsp.json' with { type: 'json' };

// Generated, reviewed SC-DSP snapshot. This is native Faust, not a variant formula.
const userParameters = (effect) => effect.descriptor.parameters.filter((p) => p.role !== 'transport');
export const nativeFaustEffect = (id) => catalog.effects.find((effect) => effect.id === id);
export function nativeFaustValues(effect, profile) {
  if (profile !== undefined && !Object.hasOwn(effect.profiles, profile)) return null;
  return profile === undefined
    ? Object.fromEntries(userParameters(effect).map((p) => [p.id, p.default]))
    : { ...effect.profiles[profile].parameters };
}
export const nativeFaustFields = (effect) =>
  userParameters(effect).map((p) => ({
    ...p,
    key: p.id,
    label: p.id,
    type: 'number',
  }));
export const nativeFaustSheets = Object.fromEntries(
  catalog.effects.map((effect) => [
    effect.id,
    {
      id: effect.id,
      variantId: effect.id,
      name: effect.name,
      label: effect.name,
      def: effect.id,
      category: effect.category,
      vst3: true,
      engine: 'faust',
      inputs: effect.descriptor.inputs,
      outputs: effect.descriptor.outputs,
      profiles: Object.keys(effect.profiles),
      summary: 'DSP Faust natif · ' + effect.sourcePath,
      parameters: userParameters(effect).map((p) => ({
        name: p.id,
        min: p.min,
        max: p.max,
        default: p.default,
        unit: p.unit,
        scale: p.scale,
        help: p.address,
      })),
      functions: userParameters(effect).map((p) => ({
        name: 'hslider',
        parameters: [
          { name: 'label', access: 'direct', impact: 'Commande Faust : ' + p.address, controls: [p.id] },
          ...['default', 'min', 'max', 'step'].map((key) => ({
            name: key,
            access: 'fixed',
            impact: String(p[key]),
            controls: [],
          })),
        ],
      })),
      calls: [{ name: 'hslider', arguments: ['label', 'default', 'min', 'max', 'step'], doc: null }],
      code: effect.source,
    },
  ]),
);
