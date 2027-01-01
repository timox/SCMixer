import { readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { z } from 'zod';
import { ApiError, parse } from './errors.js';

import { bySymbol, faustPrimitives, primitives } from './faust-primitives.js';
import catalog from './faust-dsp.json' with { type: 'json' };
export { faustPrimitives } from './faust-primitives.js';

const identifier = z
  .string()
  .regex(/^[A-Za-z][A-Za-z0-9_]*$/)
  .refine((s) => !Object.hasOwn(Object.prototype, s));
// A numeric literal preserves Faust's integer versus floating-point type.
// An array is a fixed table, not a series of runtime controls.
export const ConstantValue = z.discriminatedUnion('type', [
  z.strictObject({
    type: z.literal('integer'),
    value: z
      .number()
      .int()
      .min(-(2 ** 31))
      .max(2 ** 31 - 1),
  }),
  z.strictObject({ type: z.literal('real'), value: z.number() }),
  z.strictObject({ type: z.literal('table'), value: z.array(z.number()).min(2) }),
]);
const reference = z.union([
  z.strictObject({ parameter: identifier }),
  z.strictObject({ input: z.number().int().nonnegative() }),
  z.strictObject({ node: identifier }),
  z.strictObject({ constant: ConstantValue }),
]);
const maxMs = Math.floor((2 ** 31 - 1) / 384) - 1;
const parameter = z
  .strictObject({
    id: identifier.refine((id) => id !== 'active'),
    unit: z.string(),
    min: z.number(),
    max: z.number(),
    default: z.number(),
    step: z.number().positive(),
    role: z.literal('transport').optional(),
  })
  .refine(
    (p) =>
      (p.role === 'transport' || p.id.length <= 13) &&
      p.min < p.max &&
      p.min <= p.default &&
      p.default <= p.max &&
      (p.unit !== 'ms' || (p.min >= 0 && p.max <= maxMs)),
  );
export const FaustComposition = z.strictObject({
  name: z.string().regex(/^[A-Za-z][A-Za-z0-9_]{0,59}$/),
  description: z.string().min(1),
  inputs: z.union([z.literal(1), z.literal(2)]),
  faustName: identifier.max(60).optional(),
  allowModulation: z.literal(true).optional(),
  // Historical temporal compositions retain their existing double precision.
  // The precision/FTZ mode of a new source is an explicit authoring choice.
  compilerOptions: z.union([z.tuple([z.literal('-double')]), z.tuple([z.literal('-ftz'), z.literal('2')])]).optional(),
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

// User controls and the three transport controls use the existing native ABI.
const transport = new Map(
  catalog.effects
    .flatMap((e) => e.descriptor.parameters)
    .filter((p) => p.role === 'transport')
    .map((p) => [p.id, p]),
);
const isNumeric = (type) => ['audio', 'control', 'scalar'].includes(type);
const real = (n) => (Number.isInteger(n) && !String(n).includes('e') ? n.toFixed(1) : String(n));
const literal = (c) =>
  c.type === 'table'
    ? { value: '(' + c.value.map(real).join(',') + ')', type: 'table', length: c.value.length }
    : { value: c.type === 'integer' ? String(c.value) : real(c.value), type: 'scalar' };
const compatible = (actual, expected) =>
  actual === expected ||
  (expected === 'numeric' && isNumeric(actual)) ||
  (actual === 'scalar' && ['control', 'audio'].includes(expected));
const numericResult = (types) => (types.includes('audio') ? 'audio' : types.includes('control') ? 'control' : 'scalar');

// Lower one acyclic network to named Faust expressions. No JS audio processing.
export function composeFaust(raw) {
  const composition = parse(FaustComposition, raw, 'Composition Faust');
  const { name, description, inputs, parameters, nodes, outputs } = composition;
  const root = composition.faustName ?? name;
  if (inputs !== outputs.length)
    invalid('Le composant de transformation doit conserver la largeur du bus dans cet atelier.');
  const byId = new Map(nodes.map((n, i) => [n.id, { ...n, variable: 'n' + i }]));
  const controls = new Map(parameters.map((p, i) => [p.id, { ...p, variable: 'p' + i }]));
  if (byId.size !== nodes.length || controls.size !== parameters.length)
    invalid('Identifiant de nœud ou paramètre en double.');
  const transportParameters = parameters.filter((p) => p.role === 'transport');
  if (transportParameters.length && transportParameters.length !== transport.size)
    invalid('Contrat de transport hôte incomplet.');
  for (const p of parameters) {
    const expected = transport.get(p.id);
    if (
      Boolean(expected) !== (p.role === 'transport') ||
      (expected && ['min', 'max', 'default', 'step', 'unit'].some((key) => p[key] !== expected[key]))
    )
      invalid('Paramètre de transport non conforme : ' + p.id);
  }
  const usedControls = new Set();
  const usedChannels = new Set();
  const visiting = new Set();
  const done = new Map();
  const lines = [];
  function bind(ref, type) {
    let resolved;
    if ('parameter' in ref) {
      const p = controls.get(ref.parameter);
      if (!p) invalid('Paramètre absent : ' + ref.parameter);
      usedControls.add(ref.parameter);
      resolved = { value: p.variable, type: p.unit === 'ms' && type === 'ms' ? 'ms' : 'control' };
    } else if ('input' in ref) {
      if (ref.input >= inputs) invalid('Canal audio absent : ' + ref.input);
      usedChannels.add(ref.input);
      resolved = { value: 'in' + ref.input, type: 'audio' };
    } else if ('constant' in ref) {
      resolved = literal(ref.constant);
    } else {
      const node = byId.get(ref.node);
      if (!node) invalid('Nœud absent : ' + ref.node);
      resolved = visit(node);
    }
    if (!compatible(resolved.type, type))
      invalid('Port ou unité incompatible : ' + JSON.stringify(ref) + ' (' + resolved.type + ' → ' + type + ')');
    return resolved;
  }
  function visit(node) {
    if (done.has(node.id)) return done.get(node.id);
    if (visiting.has(node.id)) throw new ApiError('CYCLE', 409, 'Boucle de composition : ' + node.id);
    visiting.add(node.id);
    const p = bySymbol.get(node.primitive);
    if (Object.keys(node.inputs).length !== Object.keys(p.inputs).length)
      invalid('Entrées incomplètes ou inconnues : ' + node.id);
    const args = Object.entries(p.inputs).map(([port, type]) => {
      if (!Object.hasOwn(node.inputs, port)) invalid('Entrée absente : ' + node.id + '.' + port);
      return bind(node.inputs[port], type);
    });
    // Faust's composition/lambda syntax binds each upstream box once; direct
    // substitution into sc.lib (e.g. filter recurrences) can exponentially
    // expand the input graph before Faust has an opportunity to share it.
    // Use the canonical translator's box-binding convention for new primitives.
    let expression;
    if (
      p.implementation.library === 'temporal.lib' ||
      ['maxOne', 'modulo', 'union', 'a2k', 'kr2ar'].includes(p.symbol)
    ) {
      expression = p.expression(
        args.map((a) => a.value),
        args.map((a) => a.length),
      );
    } else {
      const wires = [];
      const names = [];
      const operands = args.map((a) => {
        if (['scalar', 'table'].includes(a.type)) return a.value;
        const name = 'w' + wires.length;
        wires.push(a.value);
        names.push(name);
        return name;
      });
      const body = p.expression(
        operands,
        args.map((a) => a.length),
      );
      expression = wires.length ? `(${wires.join(',')}) : \\(${names.join(',')}).(${body})` : body;
    }
    lines.push(node.variable + ' = ' + expression + ';');
    visiting.delete(node.id);
    const resolved = {
      value: node.variable,
      type: p.output === 'numeric' ? numericResult(args.map((a) => a.type)) : p.output,
    };
    done.set(node.id, resolved);
    return resolved;
  }
  const result = outputs.map((ref) => {
    const output = bind(ref, 'audio');
    if (output.type !== 'audio') invalid('Une sortie de transformation doit être audio.');
    return output.value;
  });
  if (done.size !== nodes.length || usedControls.size !== parameters.length || usedChannels.size !== inputs)
    invalid('Chaque nœud, paramètre et canal doit contribuer à une sortie.');
  const selected = faustPrimitives.filter((p) => nodes.some((n) => n.primitive === p.symbol));
  const sc = selected.find((p) => p.implementation.library === 'sc.lib');
  if (sc && !composition.compilerOptions) invalid('Précision et options Faust à déclarer pour sc.lib.');
  const sliders = [...controls.values()].map(
    ({ variable, id, default: value, min, max, step }) =>
      `${variable} = hslider("${id}",${value},${min},${max},${step});`,
  );
  // Preserve the original source layout/identity for temporal compositions.
  const temporalSource = selected.some((p) => p.implementation.library === 'temporal.lib');
  const imports = temporalSource ? library : 'import("stdfaust.lib");';
  const scImport = sc ? `\n// sc.lib @ ${sc.implementation.revision}\nsc = library("sc.lib");` : '';
  const source = `declare name "${root}";\n${imports}${scImport}\nprocess(${Array.from({ length: inputs }, (_, i) => 'in' + i).join(',')}) = ${result.join(',')} with {\n${[...sliders, ...lines].join('\n')}\n};\n`;
  const sourceSha256 = hash(source);
  const id = 'faust.composition.' + hash(JSON.stringify([composition, sourceSha256]));
  return {
    id,
    name,
    category: 'Composition Faust',
    source,
    sourcePath: sc ? 'sc.lib @ ' + sc.implementation.revision : temporalSource ? 'engine/faust/temporal.lib' : 'Faust',
    profiles: {},
    composition,
    descriptor: {
      inputs,
      outputs: outputs.length,
      sourceSha256,
      parameters: parameters.map((p) => ({ ...p, address: '/' + root + '/' + p.id, scale: 'linear' })),
      compilerOptions: composition.compilerOptions ?? ['-double'],
      ...(sc && { libraries: ['sc.lib', 'sctables.lib'] }),
      transformation: {
        description,
        declaredOperations: [...new Set(nodes.map((n) => n.primitive))],
        wetDryAvailable: true,
      },
      // The old temporal composition had no latency contract to requalify.
      // Other compositions may contain stateful DSP: never infer a measurement.
      latency: { algorithmicSamples: sc ? null : 0, lookaheadSamples: 0, intentionalDelayMs: 0, measured: false },
      primitives: selected.map((p) => ({
        symbol: p.symbol,
        kind: p.kind,
        inputs: Object.keys(p.inputs),
        outputs: [p.output],
        implementation: p.implementation,
        ...(p.cadence && { cadence: p.cadence }),
      })),
    },
  };
}
