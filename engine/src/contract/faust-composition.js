import { readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { z } from 'zod';
import { ApiError, parse } from './errors.js';

// These are signatures of existing Faust functions, not processing implementations.
// The conversion uses the actual DSP sample rate. All other data enters through ports.
const primitive = (symbol, kind, inputs, output, expression) => ({ symbol, kind, inputs, output, expression });
const primitives = [
  primitive('timeSamples', 'conversion', { ms: 'ms' }, 'samples', ([ms]) => `timeSamples(${ms})`),
  primitive('maxOne', 'routing', { samples: 'samples' }, 'positiveSamples', ([n]) => `max(1,${n})`),
  primitive('cycleClock', 'generator', { period: 'positiveSamples' }, 'samples', ([p]) => `cycleClock(${p})`),
  primitive(
    'modulo',
    'routing',
    { samples: 'samples', period: 'positiveSamples' },
    'samples',
    ([n, p]) => `(${n}%${p})`,
  ),
  primitive(
    'timeWindow',
    'modulation',
    { phase: 'samples', period: 'positiveSamples', start: 'samples', duration: 'samples' },
    'boolean',
    (args) => `timeWindow(${args.join(',')})`,
  ),
  primitive('union', 'routing', { a: 'boolean', b: 'boolean' }, 'boolean', ([a, b]) => `max(${a},${b})`),
  primitive(
    'silenceGate',
    'transformation',
    { mute: 'boolean', audio: 'audio' },
    'audio',
    (args) => `silenceGate(${args.join(',')})`,
  ),
];
export const faustPrimitives = primitives.map(({ expression: _, ...signature }) => signature);
const bySymbol = new Map(primitives.map((p) => [p.symbol, p]));
const identifier = z
  .string()
  .regex(/^[A-Za-z][A-Za-z0-9_]*$/)
  .refine((s) => !Object.hasOwn(Object.prototype, s));
const reference = z.union([
  z.strictObject({ parameter: identifier }),
  z.strictObject({ input: z.number().int().nonnegative() }),
  z.strictObject({ node: identifier }),
]);
// The original temporal conversion's safe signed sample index range at 384 kHz.
const maxMs = Math.floor((2 ** 31 - 1) / 384) - 1;
const millis = z.number().min(0).max(maxMs);
const parameter = z
  .strictObject({
    // Existing portable-layout familyKey is limited to 96 characters; the
    // immutable composition family uses 82, plus the separator. 'active'
    // is the existing bypass control of the family.
    id: identifier.max(13).refine((id) => id !== 'active'),
    unit: z.literal('ms'),
    min: millis,
    max: millis,
    default: millis,
    step: z.number().positive(),
  })
  .refine((p) => p.min < p.max && p.min <= p.default && p.default <= p.max);
export const FaustComposition = z.strictObject({
  name: z.string().regex(/^[A-Za-z][A-Za-z0-9_]{0,59}$/),
  description: z.string().min(1),
  inputs: z.union([z.literal(1), z.literal(2)]),
  parameters: z.array(parameter),
  nodes: z
    .array(
      z.strictObject({
        id: identifier,
        primitive: z.enum(primitives.map((p) => p.symbol)),
        inputs: z.record(identifier, reference),
      }),
    )
    .min(1),
  outputs: z.array(reference).min(1).max(2),
});
export const CompositionId = z.string().regex(/^faust\.composition\.[0-9a-f]{64}$/);
export const isCompositionId = (id) => CompositionId.safeParse(id).success;
const library = readFileSync(new URL('../../faust/temporal.lib', import.meta.url), 'utf8').replaceAll('\r\n', '\n');
const invalid = (message) => {
  throw new ApiError('VALIDATION', 400, message);
};
const hash = (value) => createHash('sha256').update(value).digest('hex');

// Lower an acyclic network to named Faust expressions. Faust itself performs
// all numerical processing, common-subexpression sharing and code generation.
export function composeFaust(raw) {
  const composition = parse(FaustComposition, raw, 'Composition Faust');
  const { name, description, inputs, parameters, nodes, outputs } = composition;
  if (inputs !== outputs.length)
    invalid('Le composant de transformation doit conserver la largeur du bus dans cet atelier.');
  const byId = new Map(nodes.map((n, i) => [n.id, { ...n, variable: 'n' + i }]));
  const controls = new Map(parameters.map((p, i) => [p.id, { ...p, variable: 'p' + i }]));
  if (byId.size !== nodes.length || controls.size !== parameters.length)
    invalid('Identifiant de nœud ou paramètre en double.');
  const usedControls = new Set();
  const usedChannels = new Set();
  const visiting = new Set();
  const done = new Set();
  const lines = [];
  function bind(ref, type) {
    if ('parameter' in ref) {
      const p = controls.get(ref.parameter);
      if (!p || p.unit !== type) invalid('Paramètre absent ou unité incompatible : ' + ref.parameter + ' → ' + type);
      usedControls.add(ref.parameter);
      return p.variable;
    }
    if ('input' in ref) {
      if (ref.input >= inputs || type !== 'audio') invalid('Canal audio incompatible : ' + ref.input);
      usedChannels.add(ref.input);
      return 'in' + ref.input;
    }
    const node = byId.get(ref.node);
    if (!node || bySymbol.get(node.primitive).output !== type)
      invalid('Port absent ou incompatible : ' + ref.node + ' → ' + type);
    visit(node);
    return node.variable;
  }
  function visit(node) {
    if (done.has(node.id)) return;
    if (visiting.has(node.id)) throw new ApiError('CYCLE', 409, 'Boucle de composition : ' + node.id);
    visiting.add(node.id);
    const p = bySymbol.get(node.primitive);
    if (Object.keys(node.inputs).length !== Object.keys(p.inputs).length)
      invalid('Entrées incomplètes ou inconnues : ' + node.id);
    const args = Object.entries(p.inputs).map(([port, type]) => {
      if (!Object.hasOwn(node.inputs, port)) invalid('Entrée absente : ' + node.id + '.' + port);
      return bind(node.inputs[port], type);
    });
    lines.push(node.variable + ' = ' + p.expression(args) + ';');
    visiting.delete(node.id);
    done.add(node.id);
  }
  const result = outputs.map((ref) => bind(ref, 'audio'));
  if (done.size !== nodes.length || usedControls.size !== parameters.length || usedChannels.size !== inputs)
    invalid('Chaque nœud, paramètre et canal doit contribuer à une sortie.');
  const sliders = [...controls.values()].map(
    ({ variable, id, default: value, min, max, step }) =>
      `${variable} = hslider("${id}",${value},${min},${max},${step});`,
  );
  const source = `declare name "${name}";\n${library}\nprocess(${Array.from({ length: inputs }, (_, i) => 'in' + i).join(',')}) = ${result.join(',')} with {\n${[...sliders, ...lines].join('\n')}\n};\n`;
  const sourceSha256 = hash(source);
  const id = 'faust.composition.' + hash(JSON.stringify([composition, sourceSha256]));
  return {
    id,
    name,
    category: 'Composition Faust',
    source,
    sourcePath: 'engine/faust/temporal.lib',
    profiles: {},
    composition,
    descriptor: {
      inputs,
      outputs: outputs.length,
      sourceSha256,
      parameters: parameters.map((p) => ({ ...p, address: '/' + name + '/' + p.id, scale: 'linear' })),
      compilerOptions: ['-double'],
      transformation: {
        description,
        declaredOperations: [...new Set(nodes.map((n) => n.primitive))],
        wetDryAvailable: true,
      },
      latency: { algorithmicSamples: 0, lookaheadSamples: 0, intentionalDelayMs: 0, measured: false },
      primitives: faustPrimitives
        .filter((p) => nodes.some((n) => n.primitive === p.symbol))
        .map((p) => ({ symbol: p.symbol, kind: p.kind, inputs: Object.keys(p.inputs), outputs: [p.output] })),
    },
  };
}
