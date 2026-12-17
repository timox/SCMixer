// Offline only. scsynth decodes WAV, AIFF and FLAC at the native rate.
// Bound memory independently of duration and keep filtering off the control thread.
import fs from 'node:fs/promises';
import { workerData, Worker, isMainThread } from 'node:worker_threads';

export const interpolationModes = ['nearest', 'linear', 'cubic', 'lanczos', 'sinc', 'sincHigh'];

function sinc(x) {
  return x === 0 ? 1 : Math.sin(Math.PI * x) / (Math.PI * x);
}

export function kernel(mode, fraction, ratio) {
  if (mode === 'nearest') return [fraction < 0.5 ? 1 : 0, fraction < 0.5 ? 0 : 1];
  if (mode === 'linear') return [1 - fraction, fraction];
  const t = fraction;
  if (mode === 'cubic')
    return [
      -0.5 * t * (1 - t) ** 2,
      1 - 2.5 * t * t + 1.5 * t ** 3,
      0.5 * t + 2 * t * t - 1.5 * t ** 3,
      -0.5 * t * t * (1 - t),
    ];
  if (!interpolationModes.includes(mode)) throw Error('Interpolation inconnue.');
  // Scale the bandwidth AND support on decimation. Normalise every phase for unity DC.
  const scale = Math.min(1, ratio);
  const lobes = mode === 'lanczos' ? 3 : mode === 'sinc' ? 16 : 64;
  const radius = Math.ceil(lobes / scale);
  const taps = new Float64Array(2 * radius);
  let sum = 0;
  for (let i = 0; i < taps.length; i++) {
    const x = (i - radius + 1 - t) * scale;
    const u = x / lobes;
    if (Math.abs(u) >= 1) continue;
    const window = mode === 'lanczos' ? sinc(u) : 0.42 + 0.5 * Math.cos(Math.PI * u) + 0.08 * Math.cos(2 * Math.PI * u);
    taps[i] = sinc(x) * window;
    sum += taps[i];
  }
  return taps.map((v) => v / sum);
}

async function convert({ decoded, converted, offset, channels, frames, nativeFrames, nativeRate, sampleRate, mode }) {
  const input = await fs.open(decoded, 'r');
  let output;
  try {
    output = await fs.open(converted, 'wx');
    const stride = channels * 4;
    const header = Buffer.alloc(44);
    header.write('RIFF');
    header.writeUInt32LE(36 + frames * stride, 4);
    header.write('WAVEfmt ', 8);
    header.writeUInt32LE(16, 16);
    header.writeUInt16LE(3, 20);
    header.writeUInt16LE(channels, 22);
    header.writeUInt32LE(sampleRate, 24);
    header.writeUInt32LE(sampleRate * stride, 28);
    header.writeUInt16LE(stride, 32);
    header.writeUInt16LE(32, 34);
    header.write('data', 36);
    header.writeUInt32LE(frames * stride, 40);
    await output.writeFile(header);
    const ratio = sampleRate / nativeRate;
    const radius = kernel(mode, 0, ratio).length / 2;
    const phases = new Map();
    const chunk = Math.max(1, Math.floor((65536 * Math.min(1, ratio)) / channels));
    for (let start = 0; start < frames; start += chunk) {
      const end = Math.min(frames, start + chunk);
      const first = Math.max(0, Math.floor(start / ratio) - radius);
      const last = Math.min(nativeFrames, Math.ceil(end / ratio) + radius);
      const source = new Float32Array((last - first) * channels);
      const { bytesRead } = await input.read(source, 0, source.byteLength, offset + first * stride);
      if (bytesRead !== source.byteLength) throw Error('Décodage audio incomplet.');
      const out = new Float32Array((end - start) * channels);
      for (let f = start; f < end; f++) {
        // Integer phase prevents drift over long files, including across chunk boundaries.
        const position = f * nativeRate;
        const phase = position % sampleRate;
        const base = Math.floor(position / sampleRate) - radius + 1;
        let taps = phases.get(phase);
        if (!taps) {
          taps = kernel(mode, phase / sampleRate, ratio);
          if (phases.size * taps.length < 1048576) phases.set(phase, taps);
        }
        for (let c = 0; c < channels; c++) {
          let value = 0;
          for (let j = 0; j < taps.length; j++) {
            const index = Math.max(0, Math.min(nativeFrames - 1, base + j)) - first;
            value += source[index * channels + c] * taps[j];
          }
          out[(f - start) * channels + c] = value;
        }
      }
      await output.writeFile(out);
    }
  } finally {
    await Promise.all([input.close(), output?.close()]);
  }
}

if (!isMainThread && workerData?.convertAudio) await convert(workerData);

export async function interpolateFile(settings, signal) {
  signal.throwIfAborted();
  const worker = new Worker(new URL(import.meta.url), { workerData: { ...settings, convertAudio: true } });
  const cancel = () => worker.terminate();
  signal.addEventListener('abort', cancel, { once: true });
  try {
    await new Promise((resolve, reject) => {
      worker.once('error', reject);
      worker.once('exit', (code) =>
        code === 0 ? resolve() : reject(signal.reason ?? Error('Conversion interrompue.')),
      );
    });
    signal.throwIfAborted();
  } finally {
    signal.removeEventListener('abort', cancel);
  }
}
