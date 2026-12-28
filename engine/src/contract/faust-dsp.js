import { z } from 'zod';
import { createHash } from 'node:crypto';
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
// A modulation targets an existing native Faust slider, not transport or an audio port.
const lfoTarget = z.strictObject({
  source: z.literal('lfo'),
  parameter: z.string().min(1),
  rateHz: z
    .number()
    .positive()
    .refine((value) => Number.isFinite(Math.fround(value)) && Math.fround(value) > 0),
});
export const NativeFaustModulations = z.array(lfoTarget.extend({ depth: z.number() })).min(1);
const lfoPlan = z.array(lfoTarget).min(1);

// Current descriptors have a unique flat address for each parameter. The Faust modulation selector
// is the leaf label (the full JSON address does not select the slider).
function depthField(effect, target) {
  const match = target.address.match(/^\/([^/]+)\/([^/]+)$/);
  if (!match || match[2] !== target.id || !/^[A-Za-z][A-Za-z0-9_]*$/.test(target.id)) return null;
  const id = 'modDepth_' + target.id;
  if (effect.descriptor.parameters.some((p) => p.id === id)) return null;
  const span = Math.fround(target.max - target.min);
  return {
    id,
    address: '/' + match[1] + '/' + id,
    min: -span,
    max: span,
    default: 0,
    step: target.step,
    unit: target.unit,
    scale: 'linear',
  };
}

export function nativeFaustModulation(effect, selections) {
  if (selections === undefined) return { plan: undefined, fields: [], args: {} };
  const targets = userParameters(effect);
  const known = new Map(targets.map((target, i) => [target.id, { target, i }]));
  const seen = new Set();
  const entries = [];
  for (const { parameter, rateHz, depth } of selections) {
    const found = known.get(parameter);
    if (!found || seen.has(parameter)) return null;
    seen.add(parameter);
    const field = depthField(effect, found.target);
    if (!field || (depth !== undefined && (depth < field.min || depth > field.max))) return null;
    entries.push({ ...found, rateHz, depth, field });
  }
  entries.sort((a, b) => a.i - b.i);
  return {
    plan: entries.map(({ target, rateHz }) => ({ source: 'lfo', parameter: target.id, rateHz })),
    descriptors: entries.map(({ field }) => field),
    fields: entries.map(({ target, field }) => ({
      ...field,
      key: field.id,
      label: 'Profondeur · ' + target.id,
      type: 'number',
      group: 'modulation',
    })),
    args: Object.fromEntries(
      entries.filter(({ depth }) => depth !== undefined).map(({ field, depth }) => [field.id, depth]),
    ),
  };
}

export function modulatedNativeFaust(effect, selections) {
  if (selections === undefined) return effect;
  if (!lfoPlan.safeParse(selections).success) return null;
  const modulation = nativeFaustModulation(effect, selections);
  if (!modulation) return null;
  const modifiers = modulation.plan.map(({ parameter, rateHz }, i) => {
    const target = userParameters(effect).find((p) => p.id === parameter);
    const { id, min, max, step } = modulation.fields[i];
    return `"${parameter}" : ((_ + hslider("${id}", 0, ${min}, ${max}, ${step}) * os.osc(${rateHz})) : min(${target.max}) : max(${target.min}))`;
  });
  const root = effect.descriptor.parameters[0].address.split('/')[1];
  const source = `declare name "${root}";\nimport("stdfaust.lib");\noriginal = environment {\n${effect.source}\n};\nprocess = [${modifiers.join(', ')} -> original.process];\n`;
  return {
    ...effect,
    source,
    descriptor: {
      ...effect.descriptor,
      sourceSha256: createHash('sha256').update(source).digest('hex'),
      parameters: [...effect.descriptor.parameters, ...modulation.descriptors],
    },
  };
}

// The dictionary lists the optional generated functions as such; they are not base sliders.
function sliderFunction(p, purpose) {
  return {
    name: 'hslider',
    parameters: [
      { name: 'label', access: 'direct', impact: purpose + ' : ' + p.address, controls: [p.id] },
      ...['default', 'min', 'max', 'step'].map((key) => ({
        name: key,
        access: 'fixed',
        impact: String(p[key]),
        controls: [],
      })),
    ],
  };
}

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
      lfoTargets: userParameters(effect).flatMap((p) => {
        const depth = depthField(effect, p);
        return depth
          ? [{ parameter: p.id, depthControl: depth.id, min: depth.min, max: depth.max, unit: depth.unit ?? '' }]
          : [];
      }),
      summary:
        effect.summary ??
        'DSP Faust natif · ' + effect.sourcePath + ' · Fonctions LFO uniquement si la modulation est configurée.',
      parameters: userParameters(effect).map((p) => ({
        name: p.id,
        min: p.min,
        max: p.max,
        default: p.default,
        unit: p.unit,
        scale: p.scale,
        help: p.help ?? p.address,
      })),
      functions: userParameters(effect).flatMap((p) => {
        const base = sliderFunction(p, 'Commande Faust');
        const field = depthField(effect, p);
        if (!field) return [base];
        const optional = 'Si LFO configuré pour ' + p.id + ' : ';
        return [
          base,
          sliderFunction(field, optional + 'profondeur signée'),
          {
            name: 'os.osc',
            parameters: [
              {
                name: 'freq',
                access: 'fixed',
                impact: optional + 'fréquence en Hz choisie à la conception ; sinus bipolaire.',
                controls: [],
              },
            ],
          },
          ...[
            ['min', p.max],
            ['max', p.min],
          ].map(([name, bound]) => ({
            name,
            parameters: [
              {
                name: 'x',
                access: 'direct',
                impact: optional + 'valeur de base + profondeur × sinus.',
                controls: [p.id, field.id],
              },
              { name: 'y', access: 'fixed', impact: String(bound), controls: [] },
            ],
          })),
        ];
      }),
      calls: [
        { name: 'hslider', arguments: ['label', 'default', 'min', 'max', 'step'], doc: null },
        { name: 'os.osc', arguments: ['freq'], doc: null },
        { name: 'min', arguments: ['x', 'y'], doc: null },
        { name: 'max', arguments: ['x', 'y'], doc: null },
      ],
      code: effect.source,
    },
  ]),
);
