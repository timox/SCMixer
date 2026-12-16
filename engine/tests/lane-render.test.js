import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { finishWave, renderLane } from '../src/runtime/lane-render.js';

async function temp(t) {
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'mx-render-'));
  t.after(() => fs.rm(dir, { recursive: true, force: true }));
  return dir;
}
test('rendu mono 24 bits : ajuste la dernière trame, le remplissage et les tailles RIFF', async (t) => {
  const file = path.join(await temp(t), 'test.wav');
  const wav = Buffer.alloc(44 + 64 * 3, 0x55);
  wav.write('RIFF');
  wav.write('WAVEfmt ', 8);
  wav.writeUInt32LE(16, 16);
  wav.writeUInt16LE(1, 20);
  wav.writeUInt16LE(1, 22);
  wav.writeUInt32LE(48000, 24);
  wav.writeUInt16LE(3, 32);
  wav.writeUInt16LE(24, 34);
  wav.write('data', 36);
  wav.writeUInt32LE(192, 40);
  await fs.writeFile(file, wav);
  const opts = { frames: 63, sampleFormat: 'int24', channels: 1, sampleRate: 48000, blockSize: 64 };
  await finishWave(file, opts);
  const b = await fs.readFile(file);
  assert.equal(b.length, 234);
  assert.equal(b.readUInt32LE(4), 226);
  assert.equal(b.readUInt32LE(40), 189);
  assert.equal(b.at(-1), 0);
  assert.equal(b.at(-2), 0x55);
  await assert.rejects(finishWave(file, { ...opts, frames: 65 }), /incomplet/);
});
test('rendu refusé ou annulé : ne publie aucun fichier et préserve les prises existantes', async (t) => {
  const dir = await temp(t);
  const file = path.join(dir, 'existant.wav');
  await fs.writeFile(file, 'original');
  const controller = new AbortController();
  const opts = { file, channels: 2, sampleRate: 48000, sampleFormat: 'float', signal: controller.signal };
  await assert.rejects(renderLane({ ...opts, prepare: () => 1e9 }), /capacité/);
  await assert.rejects(
    renderLane({
      ...opts,
      prepare: () => {
        controller.abort();
        return 10;
      },
    }),
    { name: 'AbortError' },
  );
  assert.deepEqual(await fs.readdir(dir), ['existant.wav']);
  assert.equal(await fs.readFile(file, 'utf8'), 'original');
});

test('un insert actif exige son extension et les états VST3 temporaires sont supprimés même sur erreur', async (t) => {
  const dir = await temp(t);
  await assert.rejects(
    renderLane({
      file: path.join(dir, 'prise.wav'),
      channels: 2,
      sampleRate: 48000,
      sampleFormat: 'float',
      options: {},
      signal: new AbortController().signal,
      prepare: async (score) => {
        await fs.writeFile(score + '.1001.vstpreset', 'programme');
        await fs.writeFile(score + '.1001.vstpreset.params', '0.35');
        return 48000;
      },
    }),
    /Extension VST3 indisponible/,
  );
  assert.deepEqual(await fs.readdir(dir), []);
});
