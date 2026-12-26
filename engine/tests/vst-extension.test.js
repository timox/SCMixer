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
    assert.equal(resolveVstExtension(dir, 'win32'), null);
    fs.mkdirSync(path.join(dir, path.dirname(file)), { recursive: true });
    fs.writeFileSync(path.join(dir, file), '');
  }
  assert.equal(resolveVstExtension(dir, 'win32'), dir);
});

test('Linux : exiger un hôte exécutable et le module natif', { skip: process.platform !== 'linux' }, (t) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'scmixer-ext-linux-'));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  for (const file of [
    'classes/VSTPlugin.sc',
    'classes/VSTPluginController.sc',
    'plugins/VSTPlugin.so',
    'plugins/host',
  ]) {
    fs.mkdirSync(path.join(dir, path.dirname(file)), { recursive: true });
    fs.writeFileSync(path.join(dir, file), '', { mode: 0o644 });
  }
  assert.equal(resolveVstExtension(dir), null);
  fs.chmodSync(path.join(dir, 'plugins/host'), 0o755);
  assert.equal(resolveVstExtension(dir), dir);
});
