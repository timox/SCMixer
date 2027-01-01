import { readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { z } from 'zod';

// One sample or more at the engine's minimum supported rate (8 kHz).
// Largest whole millisecond safely convertible to a signed 32-bit sample
// index at its maximum supported rate (384 kHz), including rounding.
const minCycleMs = 1000 / 8000;
const maxMs = Math.floor((2 ** 31 - 1) / 384) - 1;
const time = z.number().min(0).max(maxMs);
const maxPositions = (100 * 1024) / 2;
export const MicroSilenceSchedule = z.strictObject({
  y: time,
  t: z.array(time).min(1).max(maxPositions),
  cycleMs: z.number().min(minCycleMs).max(maxMs),
});

const prefix = 'faust.micro-silences.';
const sourceBody = ['temporal.lib', 'micro-silences.lib']
  .map((file) => readFileSync(new URL('../../faust/' + file, import.meta.url), 'utf8').replaceAll('\r\n', '\n'))
  .join('\n');
export const microSilenceId = (x) => prefix + x;

export function microSilenceEffect(id) {
  const match = /^faust\.micro-silences\.([1-9]\d*)$/.exec(id);
  if (!match) return undefined;
  const x = Number(match[1]);
  // The maximum possible list of non-negative times in the existing 100 KiB
  // JSON API is less than 51200 entries (at least two bytes per position).
  if (!Number.isSafeInteger(x) || x > maxPositions) return undefined;
  const parameter = (id, value, min) => ({
    id,
    address: '/MicroSilences/' + id,
    default: value,
    min,
    max: maxMs,
    step: 0.001,
    unit: 'ms',
    scale: 'linear',
  });
  const parameters = [
    parameter('cycleMs', 1000, minCycleMs),
    parameter('y', 0, 0),
    ...Array.from({ length: x }, (_, i) => parameter('t' + i, 0, 0)),
  ];
  const source = `declare name "MicroSilences";\n${sourceBody}
process = microSilences(${x}, hslider("cycleMs",1000,${minCycleMs},${maxMs},0.001),
                              hslider("y",0,0,${maxMs},0.001), ${maxMs});\n`;
  return {
    id,
    name: `Micro-silences (${x} positions)`,
    category: 'Transformation temporelle',
    source,
    sourcePath: 'engine/faust/micro-silences.lib',
    profiles: {},
    descriptor: {
      inputs: 2,
      outputs: 2,
      sourceSha256: createHash('sha256').update(source).digest('hex'),
      parameters,
      compilerOptions: ['-double'],
      // No automatic modulation of the timing contract.
      timing: 'microSilences',
      primitives: [
        { symbol: 'timeSamples', kind: 'conversion', inputs: ['ms', 'sampleRate'], outputs: ['samples'] },
        { symbol: 'cycleClock', kind: 'generator', inputs: ['period'], outputs: ['phase'] },
        {
          symbol: 'timeWindow',
          kind: 'modulation',
          inputs: ['phase', 'period', 'start', 'duration'],
          outputs: ['mute'],
        },
        { symbol: 'silenceGate', kind: 'transformation', inputs: ['mute', 'audio'], outputs: ['audio'] },
      ],
    },
  };
}
