import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { runInNewContext } from 'node:vm';
import { spawnSync } from 'node:child_process';

test(
  'installateur Windows : choisir entre mise à jour, réparation et refus à partir de components.xml',
  { skip: process.platform !== 'win32' },
  (t) => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), "SCMixer été #1 d'essai-"));
    t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
    const probe = fs.readFileSync(new URL('../../installer/installed-version.ps1', import.meta.url), 'utf8');
    const encoded = Buffer.from(probe, 'utf16le').toString('base64');
    const controller = fs.readFileSync(new URL('../../installer/config/controlscript.qs', import.meta.url), 'utf8');
    function run(target = '0.2.19') {
      const messages = [];
      const record = (id) => messages.push(id);
      const context = {
        installer: {
          value: () => target,
          execute(program, args) {
            assert.equal(program, 'node');
            const result = spawnSync(program, [...args], { windowsHide: true, encoding: 'utf8' });
            assert.ifError(result.error);
            return [result.stdout, result.status];
          },
        },
        QMessageBox: {
          information: record,
          warning: record,
          question(id) {
            record(id);
            return 2;
          },
          Yes: 1,
          No: 2,
        },
        gui: { rejectWithoutPrompt() {} },
      };
      runInNewContext(controller.replace('@VERSION_PROBE@', encoded), context);
      context.offerUpdate(dir);
      assert.equal(messages.length, 1);
      return messages[0];
    }
    const manifest = path.join(dir, 'components.xml');
    const component = (name, version) =>
      `<Package><Name>fr.scmixer.${name}</Name><Version>${version}</Version></Package>`;
    const desktop = component('desktop', '0.2.19');
    const engine = component('engine', '0.2.19');
    const sc = component('supercollider', '3.14.1');
    assert.equal(run(), 'scmixer.update.unknown');
    for (const partial of [desktop + engine, desktop + sc, desktop + engine + engine + sc]) {
      fs.writeFileSync(manifest, `<Packages>${partial}</Packages>`);
      assert.equal(run(), 'scmixer.update.unknown');
    }
    fs.writeFileSync(manifest, `<Packages>${desktop}${component('engine', '0.2.18')}${sc}</Packages>`);
    assert.equal(run(), 'scmixer.update.confirm');
    fs.writeFileSync(manifest, `<Packages>${desktop}${engine}${sc}</Packages>`);
    assert.equal(run('0.2.18'), 'scmixer.update.newer');
    assert.equal(run('0.2.19'), 'scmixer.repair.confirm');
    assert.equal(run('0.2.20'), 'scmixer.update.confirm');
  },
);
