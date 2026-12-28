// Canonical CI witness: exercise the same API export as the Studio, never fabricate revisions.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { startHarness } from '../tests/helpers/api-harness.js';
import { compactModel } from '../src/session/portable-build.js';
const temporary = fs.mkdtempSync(path.join(os.tmpdir(), 'scmixer-link-export-'));
const h = await startHarness();
const call = async (method, url, body) => {
  const response = await h.call(method, url, body);
  if (response.status >= 400) throw Error(method + ' ' + url + ' ' + JSON.stringify(response.body));
  return response.body;
};
try {
  const wav = path.join(temporary, 'reference.wav');
  // No user music: the file is a local design placeholder and its path is not exported.
  fs.writeFileSync(wav, Buffer.alloc(44));
  await call('POST', '/api/sources', { name: 'Lecteur simple', width: 2, file: { path: wav, loop: true } });
  await call('POST', '/api/sources', {
    name: 'Lecteur Link Audio',
    width: 2,
    file: { path: wav, loop: true, link: true },
  });
  const model = await call('POST', '/api/presets', { name: 'Lecteur simple et Link', template: 'session' });
  const url = '/api/models/' + model.id;
  const studio = await call('GET', url);
  const layout = structuredClone(studio.proposal);
  layout.interface ??= {};
  layout.interface.pages = {
    0: { columns: 4, cells: { '#1': 0 }, elements: { '#1': { kind: 'link-player', lane: 's1', span: [2, 2] } } },
  };
  const saved = await call('PUT', url + '/layout', { ...studio.maquette, layout });
  const exported = await call('POST', url + '/export', {
    revision: saved.revision,
    layoutRevision: saved.layoutRevision,
  });
  const output = process.argv.includes('--compact') ? compactModel(exported) : JSON.stringify(exported, null, 2);
  const target = process.argv.slice(2).find((arg) => arg !== '--compact');
  if (target) fs.writeFileSync(target, output + '\n');
  else process.stdout.write(output + '\n');
} finally {
  await h.close();
  fs.rmSync(temporary, { recursive: true });
}
