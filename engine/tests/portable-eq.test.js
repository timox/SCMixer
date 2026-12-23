import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { portableEqContract } from '../src/session/portable-eq.js';
import { EQ_EXTRA_BANDS } from '../src/contract/schemas.js';

test('Portable : le contrat de l’égaliseur de sortie suit les descripteurs de l’API', () => {
  const saved = JSON.parse(readFileSync(new URL('../src/contract/portable-eq.json', import.meta.url), 'utf8'));
  assert.deepEqual(saved, portableEqContract(), 'Relancez node engine/tools/export-portable-eq.mjs');
  for (const key of ['bypass', 'low', 'lowFreq', 'lowRs', 'midRq', 'lowMidFreq', 'rangeDb', 'controlLag'])
    assert.ok(saved.controls[key], key);
  for (const band of EQ_EXTRA_BANDS) {
    assert.ok(saved.controls[band + 'Enabled'].boolean);
    assert.ok(saved.names.includes(band + 'Name'));
  }
});
