export const VIZ_RATE_HZ = 12;
export const VIZ_FRAMES = 2048;
export const VIZ_PAIRS = 512;
export const VIZ_MAX_INDEX = 0xffff;

const HEADER_BYTES = 6;
const SAMPLES_PER_PAIR = VIZ_FRAMES / VIZ_PAIRS;

/** Le curseur désigne le prochain échantillon à écrire, donc le plus ancien à lire. */
export function encodeVizFrame(index, tap, phase, samples) {
  if (
    !Number.isInteger(index) ||
    index < 0 ||
    index > VIZ_MAX_INDEX ||
    (tap !== 0 && tap !== 1) ||
    !Number.isInteger(phase) ||
    phase < 0 ||
    phase >= VIZ_FRAMES ||
    samples.length !== VIZ_FRAMES
  )
    return null;
  const frame = Buffer.allocUnsafe(HEADER_BYTES + VIZ_PAIRS * 8);
  frame.writeUInt16LE(index, 0);
  frame[2] = tap;
  frame[3] = 0;
  frame.writeUInt16LE(VIZ_PAIRS, 4);
  for (let pair = 0; pair < VIZ_PAIRS; pair += 1) {
    let min = Infinity;
    let max = -Infinity;
    for (let sample = 0; sample < SAMPLES_PER_PAIR; sample += 1) {
      const value = samples[(phase + pair * SAMPLES_PER_PAIR + sample) % VIZ_FRAMES];
      if (!Number.isFinite(value)) return null;
      min = Math.min(min, value);
      max = Math.max(max, value);
    }
    frame.writeFloatLE(min, HEADER_BYTES + pair * 8);
    frame.writeFloatLE(max, HEADER_BYTES + pair * 8 + 4);
  }
  return frame;
}
