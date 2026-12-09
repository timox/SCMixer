import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { resolveVstExtension } from '../src/runtime/vst-extension.js';

test('active VST3 uniquement pour une extension comportant classes, UGen et hôte isolé', (t) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'scmixer-ext-'));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  for (const file of [
    'classes/VSTPlugin.sc',
    'classes/VSTPluginController.sc',
    'plugins/VSTPlugin.scx',
    'plugins/host.exe',
  ]) {
    assert.equal(resolveVstExtension(dir), null);
    fs.mkdirSync(path.join(dir, path.dirname(file)), { recursive: true });
    fs.writeFileSync(path.join(dir, file), '');
  }
  assert.equal(resolveVstExtension(dir), dir);
});
