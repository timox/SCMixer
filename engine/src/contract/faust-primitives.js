import { z } from 'zod';
import catalog from './faust-dsp.json' with { type: 'json' };

// Signatures only: the DSP is implemented by Faust and the existing, pinned
// FaustCollision library (including its 64-sample control-rate semantics).
const revisions = new Set(catalog.effects.flatMap((e) => e.provenance?.faustCollisionCommit ?? []));
if (revisions.size !== 1) throw new Error('Révision sc.lib ambiguë dans le catalogue Faust.');
const [revision] = revisions;
export const FaustSymbolReference = z.strictObject({
  library: z.string(),
  symbol: z.string(),
  revision: z.string().nullable(),
});
const ref = (library, symbol) => ({ library, symbol, revision: library === 'sc.lib' ? revision : null });
const signature = (symbol, kind, inputs, output, implementation, expression, cadence) => ({
  symbol,
  kind,
  inputs,
  output,
  implementation,
  expression,
  ...(cadence && { cadence }),
});
const temporal = (symbol, kind, inputs, output, expression, actual = symbol, library = 'temporal.lib') =>
  signature(symbol, kind, inputs, output, ref(library, actual), expression);
const builtin = (symbol, kind, inputs, output, actual, expression) =>
  signature(symbol, kind, inputs, output, ref('Faust', actual), expression);
const sc = (symbol, kind, inputs, output, actual, expression, cadence) =>
  signature(symbol, kind, inputs, output, ref('sc.lib', actual), expression, cadence);
const call = (name) => (args) => `${name}(${args.join(',')})`;
const binary = (symbol, operator) =>
  builtin(
    symbol,
    'calculation',
    { a: 'numeric', b: 'numeric' },
    'numeric',
    operator,
    ([a, b]) => `(${a}${operator}${b})`,
  );
const block = { kind: 'block', blockSamples: 64 };
const sample = { kind: 'sample' };

// "numeric" is polymorphic: the result keeps the fastest incoming cadence;
// conversion is always a separate operation. Fixed scalar values may feed
// numeric/audio/control ports without introducing a signal or a conversion.
export const primitives = [
  temporal('timeSamples', 'conversion', { ms: 'ms' }, 'samples', call('timeSamples')),
  temporal('maxOne', 'routing', { samples: 'samples' }, 'positiveSamples', ([n]) => `max(1,${n})`, 'max', 'Faust'),
  temporal('cycleClock', 'generator', { period: 'positiveSamples' }, 'samples', call('cycleClock')),
  temporal(
    'modulo',
    'routing',
    { samples: 'samples', period: 'positiveSamples' },
    'samples',
    ([n, p]) => `(${n}%${p})`,
    '%',
    'Faust',
  ),
  temporal(
    'timeWindow',
    'modulation',
    { phase: 'samples', period: 'positiveSamples', start: 'samples', duration: 'samples' },
    'boolean',
    call('timeWindow'),
  ),
  temporal('union', 'routing', { a: 'boolean', b: 'boolean' }, 'boolean', ([a, b]) => `max(${a},${b})`, 'max', 'Faust'),
  temporal('silenceGate', 'transformation', { mute: 'boolean', audio: 'audio' }, 'audio', call('silenceGate')),
  binary('multiply', '*'),
  binary('subtract', '-'),
  binary('divide', '/'),
  builtin(
    'greaterEqual',
    'calculation',
    { a: 'numeric', b: 'numeric' },
    'numeric',
    '>=',
    ([a, b]) => `float(${a}>=${b})`,
  ),
  builtin('greater', 'calculation', { a: 'numeric', b: 'numeric' }, 'numeric', '>', ([a, b]) => `float(${a}>${b})`),
  builtin('floor', 'calculation', { value: 'numeric' }, 'numeric', 'floor', call('floor')),
  builtin('exp', 'calculation', { value: 'numeric' }, 'numeric', 'exp', call('exp')),
  sc('signedPower', 'calculation', { base: 'numeric', exponent: 'numeric' }, 'numeric', 'spow', call('sc.spow')),
  sc(
    'clip',
    'transformation',
    { value: 'numeric', min: 'scalar', max: 'scalar' },
    'numeric',
    'uclip_std',
    call('sc.uclip_std'),
  ),
  sc('a2k', 'conversion', { value: 'numeric' }, 'control', 'a2k', call('sc.a2k'), block),
  sc('kr2ar', 'conversion', { value: 'control' }, 'audio', 'kr2ar', call('sc.kr2ar'), sample),
  sc('krClock', 'generator', {}, 'audio', 'krclk', () => 'sc.krclk', block),
  sc('lagKr', 'modulation', { value: 'control', seconds: 'scalar' }, 'control', 'lag_kr', call('sc.lag_kr'), block),
  sc(
    'phasor',
    'generator',
    { trigger: 'numeric', rate: 'numeric', start: 'numeric', end: 'numeric', reset: 'numeric', clock: 'audio' },
    'audio',
    'phasor_a',
    call('sc.phasor_a'),
    sample,
  ),
  sc(
    'selectTwo',
    'routing',
    { index: 'control', first: 'numeric', second: 'numeric' },
    'numeric',
    'select',
    ([i, a, b]) => `sc.select(2,${i},(${a},${b}))`,
  ),
  sc(
    'selectTable',
    'modulation',
    { index: 'control', table: 'table' },
    'control',
    'select',
    ([i, table], [, length]) => `sc.select(${length},${i},${table})`,
    block,
  ),
  sc('tanh', 'transformation', { audio: 'audio' }, 'audio', 'ntanh', call('sc.ntanh'), sample),
  sc(
    'resonantLowpass',
    'transformation',
    { audio: 'audio', frequency: 'control', rq: 'control' },
    'audio',
    'rlpf',
    call('sc.rlpf'),
    sample,
  ),
  sc(
    'removeDC',
    'transformation',
    { audio: 'audio', coefficient: 'scalar' },
    'audio',
    'leakdc',
    call('sc.leakdc'),
    sample,
  ),
];
export const faustPrimitives = primitives.map(({ expression: _, ...p }) => p);
export const bySymbol = new Map(primitives.map((p) => [p.symbol, p]));
