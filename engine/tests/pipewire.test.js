import test from 'node:test';
import assert from 'node:assert/strict';
import { pipeWireClock, resolvePipeWireServer } from '../src/runtime/pipewire.js';

test('PipeWire utilise les valeurs par défaut puis les réglages forcés', () => {
  const base = "key:'clock.rate' value:'48000'\nkey:'clock.quantum' value:'1024'";
  assert.deepEqual(pipeWireClock(base + "\nkey:'clock.force-rate' value:'0'"), {
    sampleRate: 48000,
    bufferFrames: 1024,
  });
  assert.deepEqual(
    pipeWireClock(base + "\nkey:'clock.force-rate' value:'44100'\nkey:'clock.force-quantum' value:'128'"),
    { sampleRate: 44100, bufferFrames: 128 },
  );
  assert.throws(() => pipeWireClock("key:'clock.rate' value:'48000'"), /Horloge/);
});

test(
  'PipeWire refuse un processus qui ne correspond pas à scsynth',
  { skip: process.platform !== 'linux' },
  async () => {
    await assert.rejects(
      resolvePipeWireServer({
        launcherPid: process.pid,
        sclangPid: process.ppid,
        serverPort: 57110,
        device: 'SCMixer',
      }),
      /PID/,
    );
  },
);
