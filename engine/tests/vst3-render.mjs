// Exécuté par vst3-lab.ps1 -RecallOnly après la fermeture du serveur de test.
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import path from 'node:path';
import { renderLane } from '../src/runtime/lane-render.js';

const [dir, executable, vstExtension, parameter] = process.argv.slice(2);
const sampleRate = Number(await fs.readFile(path.join(dir, 'rate'), 'utf8'));
async function render(name) {
  const file = path.join(dir, name + '.wav');
  const osc = name + '.osc';
  const presets = (await fs.readdir(dir)).filter((f) => f.startsWith(osc) && f.endsWith('.vstpreset'));
  assert.equal(presets.length, name === 'active' ? 1 : 0);
  await renderLane({
    file,
    input: path.join(dir, 'source.wav'),
    executable,
    vstExtension,
    sampleRate,
    channels: 2,
    sampleFormat: 'float',
    options: { blockSize: 64, numAudioBusChannels: 2048, numWireBufs: 256, maxNodes: 1024, memSize: 65536 },
    signal: AbortSignal.timeout(30000),
    prepare: async (score) => {
      await fs.copyFile(path.join(dir, osc), score);
      for (const preset of presets) await fs.copyFile(path.join(dir, preset), score + preset.slice(osc.length));
      return sampleRate + '|input';
    },
  });
  const wave = await fs.readFile(file);
  const start = wave.indexOf('data') + 8;
  assert.equal(wave.length - start, sampleRate * 8);
  let energy = 0;
  for (let i = 0; i < sampleRate; i++) energy += wave.readFloatLE(start + i * 8) ** 2;
  return Math.sqrt(energy / sampleRate);
}
const dry = await render('bypass');
const wet = await render('active');
assert.ok(Math.abs(dry - 0.2 / Math.SQRT2) < 0.001);
assert.ok(Number.isFinite(wet));
if (parameter) assert.ok(Math.abs(wet - dry) > 0.0001, 'Effet VST3 absent du rendu');
console.log({ dry, wet });
