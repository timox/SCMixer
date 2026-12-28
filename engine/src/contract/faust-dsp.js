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
const positiveFloat = z
  .number()
  .positive()
  .refine((value) => Number.isFinite(Math.fround(value)) && Math.fround(value) > 0);
const lfoTarget = z.strictObject({
  source: z.literal('lfo'),
  parameter: z.string().min(1),
  rateHz: positiveFloat,
});
// Milliseconds are compiled in seconds. Refuse values not representable as a positive Faust float.
const timeMs = z
  .number()
  .positive()
  .refine((value) => Number.isFinite(Math.fround(value / 1000)) && Math.fround(value / 1000) > 0);
const envelopeTarget = z.strictObject({
  source: z.literal('envelope'),
  parameter: z.string().min(1),
  attackMs: timeMs,
  releaseMs: timeMs,
});
export const NativeFaustModulations = z
  .array(
    z.discriminatedUnion('source', [
      lfoTarget.extend({ depth: z.number() }),
      envelopeTarget.extend({ depth: z.number() }),
    ]),
  )
  .min(1);
const modulationPlan = z.array(z.discriminatedUnion('source', [lfoTarget, envelopeTarget])).min(1);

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
  for (const { source, parameter, rateHz, attackMs, releaseMs, depth } of selections) {
    const plan = source === 'lfo' ? { source, parameter, rateHz } : { source, parameter, attackMs, releaseMs };
    const found = known.get(parameter);
    if (!found || seen.has(parameter)) return null;
    seen.add(parameter);
    const field = depthField(effect, found.target);
    if (!field || (depth !== undefined && (depth < field.min || depth > field.max))) return null;
    entries.push({ ...found, plan, depth, field });
  }
  entries.sort((a, b) => a.i - b.i);
  return {
    plan: entries.map(({ plan }) => plan),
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
  if (!modulationPlan.safeParse(selections).success) return null;
  const modulation = nativeFaustModulation(effect, selections);
  if (!modulation) return null;
  const modifiers = modulation.plan.map(({ parameter, source, rateHz, attackMs, releaseMs }, i) => {
    const target = userParameters(effect).find((p) => p.id === parameter);
    const { id, min, max, step } = modulation.fields[i];
    const depth = `hslider("${id}", 0, ${min}, ${max}, ${step})`;
    const sum =
      source === 'lfo'
        ? `(_ + ${depth} * os.osc(${rateHz}))`
        : `(_, (an.amp_follower_ar(${attackMs / 1000},${releaseMs / 1000}) * ${depth}) : +)`;
    return `"${parameter}" : (${sum} : min(${target.max}) : max(${target.min}))`;
  });
  const external = modulation.plan.filter(({ source }) => source === 'envelope').length;
  const inputs = effect.descriptor.spectral ? 0 : effect.descriptor.inputs;
  const route = external
    ? `route(${inputs + 1},${inputs + external},${[
        ...Array.from({ length: external }, (_, i) => `(${inputs + 1},${i + 1})`),
        ...Array.from({ length: inputs }, (_, i) => `(${i + 1},${external + i + 1})`),
      ].join(',')}) : `
    : '';
  const root = effect.descriptor.parameters[0].address.split('/')[1];
  const source = `declare name "${root}";\nimport("stdfaust.lib");\noriginal = environment {\n${effect.source}\n};\nprocess = ${route}[${modifiers.join(', ')} -> original.process];\n`;
  return {
    ...effect,
    source,
    descriptor: {
      ...effect.descriptor,
      inputs: effect.descriptor.inputs + Number(external > 0),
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
        (effect.descriptor.spectral
          ? 'PFFFT + Faust natif · FFT de 1 024 points, pas de 512. Adaptation de bloc de 64 échantillons. '
          : 'DSP Faust natif · ') +
        (effect.descriptor.spectral === 'Eclats' ? 'Graine de référence 7213. ' : '') +
        effect.sourcePath +
        ' · LFO ou enveloppe auxiliaire uniquement si la modulation est configurée.',
      parameters: userParameters(effect).map((p) => ({
        name: p.id,
        min: p.min,
        max: p.max,
        default: p.default,
        unit: p.unit,
        scale: p.scale,
        help: p.address,
      })),
      functions: userParameters(effect).flatMap((p) => {
        const base = sliderFunction(p, 'Commande Faust');
        const field = depthField(effect, p);
        if (!field) return [base];
        const optional = 'Si modulation configurée pour ' + p.id + ' : ';
        const lfo = 'Si LFO choisi pour ' + p.id + ' : ';
        const envelope = 'Si enveloppe auxiliaire choisie pour ' + p.id + ' : ';
        return [
          base,
          sliderFunction(field, optional + 'profondeur signée'),
          {
            name: 'os.osc',
            parameters: [
              {
                name: 'freq',
                access: 'fixed',
                impact: lfo + 'fréquence en Hz choisie à la conception ; sinus bipolaire.',
                controls: [],
              },
            ],
          },
          {
            name: 'an.amp_follower_ar',
            parameters: [
              {
                name: 'att',
                access: 'fixed',
                impact: envelope + 'attaque choisie en ms, convertie en secondes.',
                controls: [],
              },
              {
                name: 'rel',
                access: 'fixed',
                impact: envelope + 'relâchement choisi en ms, converti en secondes.',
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
                impact:
                  optional +
                  'valeur de base + profondeur × modulation (sinus bipolaire ou enveloppe auxiliaire unipolaire).',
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
        { name: 'an.amp_follower_ar', arguments: ['att', 'rel'], doc: null },
        { name: 'min', arguments: ['x', 'y'], doc: null },
        { name: 'max', arguments: ['x', 'y'], doc: null },
      ],
      code: effect.source,
    },
  ]),
);
