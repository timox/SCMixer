// Run from SCMixer with the engine dependencies installed.
import { readFileSync, mkdtempSync, writeFileSync, rmSync } from 'node:fs';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import assert from 'node:assert/strict';

const check = fileURLToPath(new URL('check.mjs', import.meta.url));
const sample = JSON.parse(readFileSync(process.argv[2]));
const dir = mkdtempSync(join(tmpdir(), 'scmixer-vst3-'));
try {
  function reject(model) {
    const file = join(dir, 'model.json');
    writeFileSync(file, JSON.stringify(model));
    const result = spawnSync(process.execPath, [check, file, model.modelName, '--faustcollision'], { encoding: 'utf8' });
    assert.ifError(result.error);
    assert.equal(result.status, 1, result.stderr);
  }
  reject({ ...sample, deliveryTarget: 'standalone' });
  const tampered = structuredClone(sample);
  tampered.graph.host.output.width = 3;
  reject(tampered);
  const unknown = structuredClone(sample);
  unknown.hostContent.lanes[0].steps.push({ type: 'laneFile' });
  reject(unknown);
  if (sample.hostContent.lanes.some(lane => lane.kind === 'entry')) {
    const wrongBus = structuredClone(sample);
    if (wrongBus.graph.host.sidechain) {
      wrongBus.graph.host.sidechain.width = 1;
      reject(wrongBus);
    }
    const settings = structuredClone(sample);
    const control = settings.graph.lanes.flatMap(l => l.ops).find(op => op.controls?.length);
    if (control) {
      const field = control.controls[0].control;
      const key = control.family + '.' + field;
      const style = (settings.layout.interface ??= {});
      style.constants = [key];
      style.values = { [key]: control.args[field] };
      reject(settings);
    }
  }
} finally {
  rmSync(dir, { recursive: true, force: true });
}
