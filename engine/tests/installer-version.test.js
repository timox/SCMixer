import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { runInNewContext } from 'node:vm';
import { spawnSync } from 'node:child_process';

test(
  'installateur Windows : seuls les trois composants à la version cible donnent déjà à jour',
  { skip: process.platform !== 'win32' },
  (t) => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), "SCMixer été #1 d'essai-"));
    t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
    const probe = fs.readFileSync(new URL('../../installer/installed-version.ps1', import.meta.url), 'utf8');
    const encoded = Buffer.from(probe.replace('@VERSION@', '0.1.34'), 'utf16le').toString('base64');
    const controller = fs.readFileSync(new URL('../../installer/config/controlscript.qs', import.meta.url), 'utf8');
    function run() {
      let probeStatus;
      const context = {
        installer: {
          value: () => '0.1.34',
          execute(program, args) {
            probeStatus = spawnSync(program, [...args], { windowsHide: true }).status;
            return ['', probeStatus];
          },
        },
        QMessageBox: { information() {}, question: () => 2, Yes: 1, No: 2 },
        gui: { rejectWithoutPrompt() {} },
      };
      runInNewContext(controller.replace('@VERSION_PROBE@', encoded), context);
      context.offerUpdate(dir);
      return probeStatus;
    }
    const manifest = path.join(dir, 'components.xml');
    const component = (name, version) =>
      `<Package><Name>fr.scmixer.${name}</Name><Version>${version}</Version></Package>`;
    const desktop = component('desktop', '0.1.34');
    assert.equal(run(), 1);
    const sc = component('supercollider', '3.14.1');
    fs.writeFileSync(manifest, `<Packages>${desktop}${component('engine', '0.1.34')}</Packages>`);
    assert.equal(run(), 1);
    for (const [engine, status] of [
      ['', 1],
      [component('engine', '0.1.33'), 1],
      [component('engine', '0.1.34'), 0],
    ]) {
      fs.writeFileSync(manifest, `<Packages>${desktop}${engine}${sc}</Packages>`);
      assert.equal(run(), status);
    }
  },
);
