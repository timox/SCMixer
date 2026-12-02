import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';

test('installateur Windows : seuls deux composants à la version cible donnent déjà à jour', { skip: process.platform !== 'win32' }, (t) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'scmixer-version-'));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const probe = fs.readFileSync(new URL('../../installer/installed-version.ps1', import.meta.url), 'utf8');
  const encoded = Buffer.from(probe.replace('@VERSION@', '0.1.34'), 'utf16le').toString('base64');
  const run = (input) => spawnSync('powershell.exe', ['-NoProfile', '-NonInteractive', '-EncodedCommand', encoded], {
    input, env: { ...process.env, INSTALL_ROOT: dir }, windowsHide: true,
  }).status;
  const manifest = path.join(dir, 'components.xml');
  const component = (name, version) => `<Package><Name>fr.scmixer.${name}</Name><Version>${version}</Version></Package>`;
  const desktop = component('desktop', '0.1.34');
  assert.equal(run(''), 1);
  for (const [engine, status] of [['', 1], [component('engine', '0.1.33'), 1], [component('engine', '0.1.34'), 0]]) {
    fs.writeFileSync(manifest, `<Packages>${desktop}${engine}</Packages>`);
    assert.equal(run(''), status);
    assert.equal(run(dir + '\n'), status);
  }
});
