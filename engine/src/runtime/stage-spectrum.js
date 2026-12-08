import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';
import { fileURLToPath } from 'node:url';
import { ApiError } from '../contract/errors.js';

const script = fileURLToPath(new URL('../../sc/stage-spectrum.scd', import.meta.url));
const scPath = (value) => JSON.stringify(value.replaceAll('\\', '/'));
const frames = 8192;

// Rank local peaks by added power after compensating the broadband gain.
export function spectralRise(before, after, binHz) {
  const power = (db) => 10 ** (db / 10);
  let dry = 0,
    wet = 0;
  for (let i = 0; i < before.length; ++i) {
    if (before[i] <= -120 || after[i] <= -120) continue;
    dry += power(before[i]);
    wet += power(after[i]);
  }
  const gain = dry ? wet / dry : 1;
  let best = 0,
    rise = null;
  for (let i = 0; i < after.length; ++i) {
    const hz = (i + 1) * binHz;
    if (hz < 20 || hz > 20000 || after[i] <= before[i] || after[i] < after[i - 1] || after[i] < after[i + 1]) continue;
    const added = power(after[i]) - (before[i] > -120 ? gain * power(before[i]) : 0);
    if (added <= Math.max(best, power(after[i]) * 1e-8)) continue;
    best = added;
    rise = { hz, beforeDb: before[i], afterDb: after[i], deltaDb: before[i] <= -120 ? null : after[i] - before[i] };
  }
  return rise;
}

// Release the command queue once both taps are installed so live settings remain responsive.
export async function beginStageSpectrum(query, nodeId, input, output) {
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'scmixer-spectrum-'));
  const file = path.join(dir, 'spectrum.json');
  const done = path.join(dir, 'done');
  const command = `${scPath(script)}.load.value(${nodeId}, ${input}, ${output}, ${frames}, ${scPath(file)}, ${scPath(done)})`;
  try {
    if ((await query(command)) !== 'started') throw new ApiError('SC_COMMAND_FAILED', 502, 'Sonde indisponible.');
  } catch (error) {
    await fs.rm(dir, { recursive: true, force: true });
    throw error;
  }
  async function finish() {
    try {
      const deadline = Date.now() + 10000;
      let status;
      while (!status && Date.now() < deadline) {
        try {
          status = await fs.readFile(done, 'utf8');
        } catch (error) {
          if (error.code !== 'ENOENT') throw error;
        }
        if (!status) await delay(25);
      }
      if (status !== 'ok')
        throw new ApiError('SC_COMMAND_FAILED', 502, status || 'Délai de capture spectrale dépassé.');
      const [sampleRate, before, after] = JSON.parse(await fs.readFile(file, 'utf8'));
      if (
        !(Number.isFinite(sampleRate) && sampleRate > 0) ||
        ![before, after].every(
          (bins) => Array.isArray(bins) && bins.length === frames / 2 - 1 && bins.every(Number.isFinite),
        )
      ) {
        throw new ApiError('SC_COMMAND_FAILED', 502, 'Spectre incomplet.');
      }
      const binHz = sampleRate / frames;
      return { capturedAt: new Date().toISOString(), binHz, before, after, rise: spectralRise(before, after, binHz) };
    } finally {
      await fs.rm(dir, { recursive: true, force: true });
    }
  }
  return { finish };
}
