import test from 'node:test';
import assert from 'node:assert/strict';
import { encodeVizFrame, VIZ_FRAMES, VIZ_PAIRS } from '../src/contract/viz.js';

test('réordonne la fenêtre circulaire puis encode ses min/max en little-endian', () => {
  const phase = VIZ_FRAMES - 2;
  const history = Array.from({ length: VIZ_FRAMES }, (_, i) => i);
  const frame = encodeVizFrame(513, 1, phase, history);
  assert.deepEqual([...frame.subarray(0, 6)], [1, 2, 1, 0, 0, 2]);
  assert.equal(frame.length, 6 + VIZ_PAIRS * 8);
  assert.equal(frame.readFloatLE(6), 0);
  assert.equal(frame.readFloatLE(10), VIZ_FRAMES - 1);
  assert.equal(frame.readFloatLE(14), 2);
  assert.equal(frame.readFloatLE(18), 5);
  assert.equal(frame.readFloatLE(frame.length - 4), phase - 1);
});

test('refuse les fenêtres incomplètes, non finies et les en-têtes invalides', () => {
  const history = Array(VIZ_FRAMES).fill(0);
  assert.equal(encodeVizFrame(0, 0, 0, history.slice(1)), null);
  assert.equal(encodeVizFrame(65536, 0, 0, history), null);
  assert.equal(encodeVizFrame(0, 2, 0, history), null);
  assert.equal(encodeVizFrame(0, 0, VIZ_FRAMES, history), null);
  history[42] = Infinity;
  assert.equal(encodeVizFrame(0, 0, 0, history), null);
});
