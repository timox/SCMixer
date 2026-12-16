import { mkdtempSync } from 'node:fs';
import fs from 'node:fs/promises';
import path from 'node:path';
import { spawn } from 'node:child_process';
import { RECORDING_MAX_DATA_BYTES, RECORDING_MIN_FREE_BYTES, SAMPLE_FORMAT_BYTES } from './recorder.js';

// scsynth finishes the last DSP block. Keep only the original duration and
// update RIFF, data and (for float WAV) fact, including odd 24-bit mono sizes.
export async function finishWave(file, { frames, channels, sampleRate, sampleFormat, blockSize }) {
  const handle = await fs.open(file, 'r+');
  try {
    const header = Buffer.alloc(4096);
    const { bytesRead } = await handle.read(header, 0, header.length, 0);
    const invalid = () => {
      throw Error('WAV incomplet ou format de rendu inattendu.');
    };
    if (header.toString('ascii', 0, 4) !== 'RIFF' || header.toString('ascii', 8, 12) !== 'WAVE') invalid();
    const stride = channels * SAMPLE_FORMAT_BYTES[sampleFormat];
    let valid = false,
      fact;
    for (let i = 12; i + 8 <= bytesRead;) {
      const tag = header.toString('ascii', i, i + 4),
        size = header.readUInt32LE(i + 4);
      const start = i + 8;
      if (tag === 'fmt ' && size >= 16 && start + size <= bytesRead) {
        valid =
          header.readUInt16LE(start) === (sampleFormat === 'float' ? 3 : 1) &&
          header.readUInt16LE(start + 2) === channels &&
          header.readUInt32LE(start + 4) === sampleRate &&
          header.readUInt16LE(start + 12) === stride;
      }
      if (tag === 'fact' && size >= 4) fact = start;
      if (tag === 'data') {
        const bytes = frames * stride;
        if (
          !valid ||
          size < bytes ||
          size > (Math.ceil(frames / blockSize) + 1) * blockSize * stride ||
          (await handle.stat()).size < start + size
        )
          invalid();
        const end = start + bytes + (bytes % 2);
        header.writeUInt32LE(end - 8, 4);
        header.writeUInt32LE(bytes, i + 4);
        if (fact) header.writeUInt32LE(frames, fact);
        await handle.truncate(end);
        if (bytes % 2) await handle.write(Buffer.alloc(1), 0, 1, end - 1);
        await handle.writeFile(header.subarray(0, start));
        return;
      }
      i = start + size + (size % 2);
    }
    invalid();
  } finally {
    await handle.close();
  }
}

export async function renderLane({
  prepare,
  file,
  executable,
  vstExtension,
  input,
  signal,
  options,
  channels,
  sampleFormat,
  sampleRate,
}) {
  const dir = mkdtempSync(path.join(path.dirname(file), '.scmixer-'));
  try {
    const score = path.join(dir, 'score.osc'),
      tmp = path.join(dir, 'render.wav');
    const [length, mode] = String(await prepare(score)).split('|');
    const frames = Number(length);
    const direct = mode === 'input';
    if (direct && !input) throw Error('Source du rendu indisponible.');
    signal.throwIfAborted();
    if (!Number.isSafeInteger(frames) || frames <= 0) throw Error('Durée de rendu indisponible.');
    const bytes = frames * channels * SAMPLE_FORMAT_BYTES[sampleFormat];
    if (bytes >= RECORDING_MAX_DATA_BYTES) throw Error('Le rendu dépasse la capacité du fichier WAV.');
    const disk = await fs.statfs(dir);
    if (disk.bavail * disk.bsize < bytes + RECORDING_MIN_FREE_BYTES)
      throw Error('Espace disque insuffisant pour le rendu.');
    const { blockSize, numAudioBusChannels, numWireBufs, maxNodes, memSize } = options;
    const hasVst = (await fs.readdir(dir)).some((name) => name.endsWith('.vstpreset'));
    if (hasVst && !vstExtension) throw Error('Extension VST3 indisponible pour le rendu.');
    const plugins = path.isAbsolute(executable)
      ? path.join(path.dirname(executable), 'plugins')
      : process.env.SC_PLUGIN_PATH;
    const search = [plugins, hasVst && path.join(vstExtension, 'plugins')].filter(Boolean).join(path.delimiter);
    const args = [
      ...(search ? ['-U', search] : []),
      '-Z',
      blockSize,
      '-D',
      0,
      '-i',
      direct ? channels : 0,
      '-o',
      channels,
      '-z',
      blockSize,
      '-a',
      numAudioBusChannels,
      '-w',
      numWireBufs,
      '-n',
      maxNodes,
      '-m',
      memSize,
      '-N',
      score,
      direct ? input : '_',
      tmp,
      sampleRate,
      'WAV',
      sampleFormat,
    ];
    await new Promise((resolve, reject) => {
      const child = spawn(executable, args.map(String), { windowsHide: true, stdio: ['ignore', 'pipe', 'pipe'] });
      let failure,
        tail = '';
      const cancel = () => child.kill();
      signal.addEventListener('abort', cancel, { once: true });
      if (signal.aborted) cancel();
      child.on('error', (error) => {
        failure = error;
      });
      for (const pipe of [child.stdout, child.stderr]) {
        pipe.setEncoding('utf8');
        let previous = '';
        pipe.on('data', (data) => {
          const msg = previous + data;
          tail = (tail + data).slice(-600);
          if (
            /FAILURE IN SERVER|exception in GraphDef|NRT synthesis failed|ERROR:|UGen .*not (installed|defined)|could not open|failed to open|couldn't (open|load|read program)|VSTPlugin: (no plugin|couldn't set|plugin crashed)|not a valid VST/i.test(
              msg,
            )
          )
            failure ??= Error(msg.slice(-500));
          previous = msg.slice(-120);
        });
      }
      child.once('close', (code) => {
        signal.removeEventListener('abort', cancel);
        if (failure || code !== 0 || signal.aborted)
          reject(failure ?? signal.reason ?? Error('Échec du rendu SuperCollider (' + code + '). ' + tail));
        else resolve();
      });
    });
    await finishWave(tmp, { frames, channels, sampleRate, sampleFormat, blockSize });
    signal.throwIfAborted();
    // Exclusive publication on the same volume. Never replace an existing take.
    await fs.link(tmp, file);
  } finally {
    await fs.rm(dir, { force: true, recursive: true, maxRetries: 3 });
  }
}
