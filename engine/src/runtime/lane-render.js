import { interpolateFile, interpolationModes } from './render-interpolation.js';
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
        return start;
      }
      i = start + size + (size % 2);
    }
    invalid();
  } finally {
    await handle.close();
  }
}

export async function renderLane({
  onProgress,
  prepare,
  interpolation,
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
    const [length, mode, sourceChannels, rate, count] = String(await prepare(score)).split('|');
    signal.throwIfAborted();
    const frames = Number(length);
    const master = mode === 'master' || mode === 'masterDisk';
    const direct = mode === 'input' || mode === 'master';
    if (Boolean(interpolation) !== master || (master && !interpolationModes.includes(interpolation)))
      throw Error('Mode de rendu incompatible.');
    const inputs = master ? Number(sourceChannels) : channels;
    const nativeRate = Number(rate),
      nativeFrames = Number(count);
    if (
      master &&
      (![nativeRate, nativeFrames, inputs].every((v) => Number.isSafeInteger(v) && v > 0) ||
        inputs > 256 ||
        Math.round((nativeFrames * sampleRate) / nativeRate) !== frames)
    )
      throw Error('Format audio incompatible.');
    const convert = master && nativeRate !== sampleRate;
    if (direct && !input) throw Error('Source du rendu indisponible.');
    if (!Number.isSafeInteger(frames) || frames <= 0) throw Error('Durée de rendu indisponible.');
    const bytes = frames * channels * SAMPLE_FORMAT_BYTES[sampleFormat];
    if (bytes >= RECORDING_MAX_DATA_BYTES) throw Error('Le rendu dépasse la capacité du fichier WAV.');
    const disk = await fs.statfs(dir);
    const extra = convert ? (nativeFrames + frames) * inputs * 4 : 0;
    if (convert && Math.max(nativeFrames, frames) * inputs * 4 >= RECORDING_MAX_DATA_BYTES)
      throw Error('La conversion dépasse la capacité du WAV temporaire.');
    if (disk.bavail * disk.bsize < bytes + extra + RECORDING_MIN_FREE_BYTES)
      throw Error('Espace disque insuffisant pour le rendu.');
    const { blockSize, numAudioBusChannels, numWireBufs, maxNodes, memSize } = options;
    const hasVst = (await fs.readdir(dir)).some((name) => name.endsWith('.vstpreset'));
    if (hasVst && !vstExtension) throw Error('Extension VST3 indisponible pour le rendu.');
    const plugins = path.isAbsolute(executable)
      ? path.join(path.dirname(executable), 'plugins')
      : process.env.SC_PLUGIN_PATH;
    const search = [plugins, hasVst && path.join(vstExtension, 'plugins')].filter(Boolean).join(path.delimiter);
    // Suivre les octets réellement écrits par scsynth ou le worker, sans interroger le serveur audio.
    async function track(stage, target, total, run) {
      if (!onProgress) return run();
      const start = performance.now();
      onProgress({ stage, percent: 0 });
      let active = true;
      const timer = setInterval(async () => {
        const stat = await fs.stat(target).catch(() => null);
        if (!active || !stat) return;
        const ratio = Math.min(1, Math.max(0, stat.size - 44) / total);
        const elapsed = (performance.now() - start) / 1000;
        onProgress({
          stage,
          percent: Math.min(99, Math.floor(ratio * 100)),
          ...(ratio > 0 && ratio < 1 && elapsed >= 1 && { remaining: Math.ceil((elapsed * (1 - ratio)) / ratio) }),
        });
      }, 500);
      try {
        return await run();
      } finally {
        active = false;
        clearInterval(timer);
      }
    }
    if (convert) {
      const decoded = path.join(dir, 'decoded.wav');
      const converted = path.join(dir, 'converted.wav');
      await track('decode', decoded, nativeFrames * inputs * 4, () =>
        runSynth(
          executable,
          [
            ...(plugins ? ['-U', plugins] : []),
            '-D',
            0,
            '-i',
            inputs,
            '-o',
            inputs,
            '-z',
            blockSize,
            '-a',
            Math.max(numAudioBusChannels, inputs * 2 + 16),
            '-w',
            Math.max(numWireBufs, inputs * 2),
            '-N',
            score + '.decode',
            input,
            decoded,
            nativeRate,
            'WAV',
            'float',
          ],
          signal,
        ),
      );
      const offset = await finishWave(decoded, {
        frames: nativeFrames,
        channels: inputs,
        sampleRate: nativeRate,
        sampleFormat: 'float',
        blockSize,
      });
      await track('convert', converted, frames * inputs * 4, () =>
        interpolateFile(
          {
            decoded,
            converted,
            offset,
            channels: inputs,
            frames,
            nativeFrames,
            nativeRate,
            sampleRate,
            mode: interpolation,
          },
          signal,
        ),
      );
      input = converted;
    }
    const args = [
      ...(search ? ['-U', search] : []),
      '-Z',
      blockSize,
      '-D',
      0,
      '-i',
      direct ? inputs : 0,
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
    await track('render', tmp, bytes, () => runSynth(executable, args, signal));
    onProgress?.({ stage: 'finish', percent: 100 });
    await finishWave(tmp, { frames, channels, sampleRate, sampleFormat, blockSize });
    signal.throwIfAborted();
    // Exclusive publication on the same volume. Never replace an existing take.
    await fs.link(tmp, file);
  } finally {
    await fs.rm(dir, { force: true, recursive: true, maxRetries: 3 });
  }
}

function runSynth(executable, args, signal) {
  return new Promise((resolve, reject) => {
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
}
