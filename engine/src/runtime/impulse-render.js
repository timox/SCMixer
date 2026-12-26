import { standardPlugins } from './sc-plugins.js';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import net from 'node:net';
import { randomUUID } from 'node:crypto';
import { spawn } from 'node:child_process';
import { excitation, warmupFrames, impulseFrames } from './impulse-spectrum.js';
import { computeServerOptions } from './server-options.js';

const missingUGen = /UGen .*not installed|UGen .*not defined|unknown UGen/i;
const failed = /FAILURE IN SERVER|exception in GraphDef|NRT synthesis failed|ERROR:/i;
const streaming = process.platform === 'win32';
const slots = streaming ? 32 : 1;

// scsynth reads ahead before rendering the current block. The final two bundles acknowledge
// a completed slot, after its last block has reached the interleaved float file.
function bundle(time, message = Buffer.alloc(0)) {
  const b = Buffer.alloc(20 + (message.length ? 4 + message.length : 0));
  b.writeUInt32BE(b.length - 4);
  b.write('#bundle', 4);
  b.writeBigUInt64BE(time, 12);
  if (message.length) {
    b.writeUInt32BE(message.length, 20);
    message.copy(b, 24);
  }
  return b;
}
const freeGroup = Buffer.alloc(20);
freeGroup.write('/g_freeAll');
freeGroup.write(',i', 12);

function waitForPackets(worker, packets, signal) {
  worker.expected += packets.length;
  return new Promise((resolve, reject) => {
    const abort = () => reject(signal.reason);
    const timer = setTimeout(() => reject(Error('Délai du rendu SuperCollider dépassé.')), 5000);
    worker.notify = () => {
      if (worker.error) reject(worker.error);
      else if (worker.lines >= worker.expected) resolve();
    };
    worker.clear = () => {
      clearTimeout(timer);
      signal?.removeEventListener('abort', abort);
      worker.notify = null;
    };
    signal?.addEventListener('abort', abort, { once: true });
    if (signal?.aborted) abort();
    else {
      worker.stream.write(Buffer.concat(packets));
      worker.notify();
    }
  }).finally(() => worker.clear());
}

async function start(spec, bundledOnly) {
  const { sampleRate, blockSize, executable, buses, wires, memory } = spec;
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'scmixer-response-'));
  const input = path.join(dir, 'input.wav'),
    file = path.join(dir, 'output.raw');
  let pipe, child;
  try {
    const wave = excitation(true, sampleRate);
    const frames = (wave.length - 44) / 8;
    const stride = Math.ceil((frames + blockSize * 2) / blockSize) * blockSize;
    const repeated = Buffer.alloc(44 + slots * stride * 8);
    wave.copy(repeated, 0, 0, 44);
    repeated.writeUInt32LE(repeated.length - 8, 4);
    repeated.writeUInt32LE(repeated.length - 44, 40);
    for (let i = 0; i < slots; i++) wave.copy(repeated, 44 + i * stride * 8, 44);
    await fs.writeFile(input, repeated);
    const plugins = standardPlugins(executable);
    const bundled =
      bundledOnly &&
      plugins &&
      (await fs.stat(plugins).then(
        (s) => s.isDirectory(),
        () => false,
      ));
    // scsynth opens a named score in binary mode. On Windows stdin treats byte 0x1a as EOF.
    const scorePath = streaming ? '\\\\.\\pipe\\scmixer-response-' + randomUUID() : '_';
    let connected;
    if (streaming) {
      pipe = net.createServer();
      connected = new Promise((resolve) => pipe.once('connection', resolve));
      await new Promise((resolve, reject) => {
        pipe.once('error', reject);
        pipe.listen(scorePath, resolve);
      });
    }
    child = spawn(
      executable,
      [
        ...(bundled ? ['-U', plugins] : []),
        '-i',
        '2',
        '-o',
        '2',
        '-z',
        String(blockSize),
        '-a',
        String(buses),
        '-w',
        String(wires),
        '-m',
        String(memory),
        '-D',
        '0',
        '-Z',
        String(blockSize),
        '-N',
        scorePath,
        input,
        file,
        String(sampleRate),
        'RAW',
        'float',
      ],
      { windowsHide: true },
    );
    const worker = {
      spec,
      dir,
      file,
      child,
      stream: child.stdin,
      bundled,
      index: 0,
      stride,
      wave,
      log: '',
      lines: 0,
      expected: -1,
    };
    const report = (chunk) => {
      worker.log += chunk.toString();
      const last = worker.log.lastIndexOf('\n');
      if (last < 0) return;
      const lines = worker.log.slice(0, last + 1);
      worker.log = worker.log.slice(last + 1);
      if (failed.test(lines) || missingUGen.test(lines))
        worker.error ??= Object.assign(Error(lines.trim()), { log: lines });
      worker.lines += (lines.match(/^nextOSCPacket /gm) ?? []).length;
      worker.notify?.();
    };
    child.stdout.on('data', report);
    child.stderr.on('data', (chunk) => {
      if (failed.test(chunk) || missingUGen.test(chunk))
        worker.error ??= Object.assign(Error(chunk.toString()), { log: chunk.toString() });
      worker.notify?.();
    });
    child.stdin.on('error', () => {});
    child.on('error', (error) => {
      worker.error = error;
      worker.notify?.();
    });
    worker.closed = new Promise((resolve) =>
      child.once('close', (code) => {
        if (code !== 0 || !worker.ending) worker.error ??= Error('Arrêt du rendu SuperCollider (' + code + ').');
        worker.notify?.();
        resolve();
      }),
    );
    if (streaming) {
      let timer;
      try {
        worker.stream = await Promise.race([
          connected,
          worker.closed.then(() => {
            throw worker.error;
          }),
          new Promise((_, reject) => {
            timer = setTimeout(() => reject(Error('Connexion NRT expirée.')), 5000);
          }),
        ]);
        worker.stream.on('error', (error) => {
          worker.error = error;
          worker.notify?.();
        });
        pipe.close();
        pipe = null;
        await waitForPackets(worker, [bundle(0n), bundle(0n)]);
      } catch (error) {
        child.kill();
        await worker.closed;
        throw error;
      } finally {
        clearTimeout(timer);
      }
    }
    return worker;
  } catch (error) {
    pipe?.close();
    await fs.rm(dir, { recursive: true, force: true });
    throw error;
  }
}

async function release(ready) {
  const worker = await ready.catch(() => null);
  if (!worker) return;
  worker.child.kill();
  await Promise.all([worker.closed, worker.next && release(worker.next)]);
  await fs.rm(worker.dir, { recursive: true, force: true });
}

async function run(worker, spec, score, output, signal) {
  const { blockSize, sampleRate } = spec;
  const offset = worker.index * worker.stride;
  const ticks = (samples) => BigInt(Math.round((samples / sampleRate) * 2 ** 32));
  const startTime = offset ? ticks(offset + blockSize / 2) : 0n;
  const finishTime = ticks(offset + worker.stride + blockSize / 2);
  // A block-centred fence works with both scsynth's integer OSC tick clock and its sample clock.
  const packets = [];
  for (let p = 0; p < score.length;) {
    const size = score.readUInt32BE(p);
    if (size < 16 || p + 4 + size > score.length || score.toString('ascii', p + 4, p + 11) !== '#bundle')
      throw Error('Partition OSC invalide.');
    const packet = Buffer.from(score.subarray(p, p + 4 + size));
    packet.writeBigUInt64BE(packet.readBigUInt64BE(12) + startTime, 12);
    packets.push(packet);
    p += size + 4;
  }
  packets.push(bundle(finishTime, freeGroup), bundle(finishTime));
  if (streaming) await waitForPackets(worker, packets, signal);
  else {
    // When stdout is block-buffered, EOF is the portable completion fence.
    worker.ending = true;
    const abort = () => worker.child.kill();
    signal?.addEventListener('abort', abort, { once: true });
    const timeout = setTimeout(abort, 30000);
    try {
      signal?.throwIfAborted();
      worker.child.stdin.end(Buffer.concat(packets));
      await worker.closed;
      signal?.throwIfAborted();
      if (worker.error) throw worker.error;
    } finally {
      clearTimeout(timeout);
      signal?.removeEventListener('abort', abort);
    }
  }
  const frames = (warmupFrames + impulseFrames) * (output ? 2 : 1);
  const bytes = Buffer.allocUnsafe(44 + frames * 8);
  worker.wave.copy(bytes, 0, 0, 44);
  bytes.writeUInt32LE(bytes.length - 8, 4);
  bytes.writeUInt32LE(bytes.length - 44, 40);
  const fd = await fs.open(worker.file, 'r');
  try {
    const { bytesRead } = await fd.read(bytes, 44, frames * 8, offset * 8);
    if (bytesRead !== frames * 8) throw Error('Capture SuperCollider incomplète.');
  } finally {
    await fd.close();
  }
  worker.index++;
  return bytes;
}

function specification({ width, requiredAudioBuses = 0, sampleRate, blockSize, executable }) {
  const sizing = computeServerOptions({ maxSourceWidth: width, maxSources: 1, sampleRate });
  return {
    sampleRate,
    blockSize,
    executable,
    buses: Math.max(requiredAudioBuses, sizing.numAudioBusChannels),
    wires: sizing.numWireBufs,
    memory: sizing.memSize,
  };
}

export function createImpulseRenderer() {
  let spare;
  function put(spec, ready) {
    if (spare) release(spare.ready).catch(() => {});
    spare = { spec, ready };
    ready.catch(() => {});
  }
  function take(spec) {
    const capacity = spare?.spec;
    if (
      !capacity ||
      spec.executable !== capacity.executable ||
      spec.sampleRate !== capacity.sampleRate ||
      spec.blockSize !== capacity.blockSize ||
      spec.wires > capacity.wires ||
      spec.memory > capacity.memory ||
      spec.buses > capacity.buses
    )
      return start(spec, true);
    const ready = spare.ready;
    spare = null;
    return ready;
  }
  async function render(settings) {
    const spec = specification(settings);
    const { output, sampleRate, blockSize, prepare, signal } = settings;
    let ready = take(spec);
    try {
      const worker = await ready;
      signal?.throwIfAborted();
      const score = path.join(worker.dir, 'score.osc');
      const frames = (warmupFrames + impulseFrames) * (output ? 2 : 1);
      if ((await prepare(score, (frames + blockSize) / sampleRate)) !== 'ok') throw Error('Partition non confirmée.');
      const bytes = await fs.readFile(score);
      let result = worker,
        wave;
      try {
        wave = await run(worker, spec, bytes, output, signal);
      } catch (error) {
        if (signal?.aborted || !worker.bundled || !missingUGen.test(error.log)) throw error;
        // The score references SynthDefs in the first worker's private directory.
        const fallback = start(spec, false);
        try {
          result = await fallback;
          wave = await run(result, spec, bytes, output, signal);
        } catch (cause) {
          await release(fallback);
          throw cause;
        }
        await release(ready);
        ready = fallback;
      }
      signal?.throwIfAborted();
      if (streaming) {
        if (result.index === slots / 2) {
          result.next = start(result.spec, result.bundled);
          result.next.catch(() => {});
        }
        if (result.index < slots) {
          put(result.spec, ready);
          ready = null;
        } else {
          put(result.spec, result.next);
          result.next = null;
        }
      }
      return wave;
    } finally {
      if (ready) await release(ready);
    }
  }
  render.warm = async (settings) => {
    if (!streaming) return;
    const spec = specification(settings),
      ready = start(spec, true);
    put(spec, ready);
    try {
      await ready;
    } catch (error) {
      if (spare?.ready === ready) spare = null;
      throw error;
    }
  };
  render.dispose = async () => {
    const old = spare;
    spare = null;
    if (old) await release(old.ready);
  };
  return render;
}

export const renderImpulse = createImpulseRenderer();
