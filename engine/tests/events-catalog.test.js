import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync, existsSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join, basename } from 'node:path';
import YAML from 'yaml';
import { EVENT_CATALOG, eventConventionProblem } from '../src/contract/events.js';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const read = (p) => readFileSync(join(root, p), 'utf8');
const names = Object.keys(EVENT_CATALOG).sort();

test('catalogue des événements : chaque send() de server.js y figure', () => {
  const server = read('src/api/server.js');
  const sent = new Set([...server.matchAll(/send\('([^']+)'/g)].map((m) => m[1]));
  assert.ok(sent.size > 0);
  for (const name of sent) assert.ok(EVENT_CATALOG[name], `${name} absent du catalogue`);
  // send(event.type, …) relaie les mesures : leurs types viennent du relais.
  const relay = read('src/runtime/meter-relay.js');
  for (const [, name] of relay.matchAll(/type: '([A-Za-z.]+)'/g))
    assert.ok(EVENT_CATALOG[name], `${name} absent du catalogue`);
});

test('catalogue des événements : identique aux événements de l’OpenAPI', () => {
  const spec = YAML.parse(read('openapi.yaml'));
  assert.deepEqual(Object.keys(spec['x-websocket'].events).sort(), names);
});

test('catalogue des événements : conventions et champs de charge', () => {
  const spec = YAML.parse(read('openapi.yaml'));
  for (const name of names) {
    const entry = EVENT_CATALOG[name];
    assert.equal(eventConventionProblem(name, entry), null);
    const data = spec['x-websocket'].events[name].data;
    const required = data.required ?? [];
    if (entry.kind === 'object') {
      assert.ok(required.includes(entry.id), `${name} : ${entry.id} requis`);
      assert.ok(required.includes(entry.revision), `${name} : ${entry.revision} requis`);
    }
  }
  assert.match(
    eventConventionProblem('presetsChanged', { kind: 'object', id: 'id', revision: 'r' }),
    /<objet>\.changed/,
  );
});

test('catalogue des événements : les abonnés existent et citent l’événement', () => {
  const files = new Map();
  const walk = (dir) => {
    for (const f of readdirSync(dir, { withFileTypes: true })) {
      const p = join(dir, f.name);
      if (f.isDirectory()) walk(p);
      else if (/\.(cpp|h|qml)$/.test(f.name)) files.set(basename(p), p);
    }
  };
  for (const dir of ['../desktop/src', '../desktop/qml']) if (existsSync(join(root, dir))) walk(join(root, dir));
  for (const name of names) {
    for (const sub of EVENT_CATALOG[name].subscribers) {
      assert.ok(files.has(sub), `${name} : abonné ${sub} introuvable`);
      assert.ok(readFileSync(files.get(sub), 'utf8').includes(`"${name}"`), `${name} non cité dans ${sub}`);
    }
  }
});

test('sources.changed et outputs.changed : un objet modifié s’annonce avec { id, revision }', async (t) => {
  const { startHarness } = await import('./helpers/api-harness.js');
  const h = await startHarness();
  t.after(() => h.close());
  const events = [];
  for (const name of ['sources.changed', 'outputs.changed']) h.engine.on(name, (data) => events.push({ name, data }));
  const created = await h.call('POST', '/api/sources', { name: 'A', firstChannel: 1, width: 2 });
  assert.equal(created.status, 201);
  const id = created.body.id;
  const first = events.find((e) => e.name === 'sources.changed' && e.data.id === id);
  assert.ok(first && Number.isInteger(first.data.revision));
  assert.equal(
    events.some((e) => e.name === 'outputs.changed'),
    false,
  );
  events.length = 0;
  assert.equal((await h.call('DELETE', '/api/sources/' + id)).status < 300, true);
  const gone = events.find((e) => e.name === 'sources.changed' && e.data.id === id);
  assert.equal(gone.data.removed, true);
  assert.ok(gone.data.revision > first.data.revision);
});

test('presets.changed et vstCatalog.changed : création, suppression et réglage s’annoncent', async (t) => {
  const { startHarness } = await import('./helpers/api-harness.js');
  const h = await startHarness();
  t.after(() => h.close());
  const events = [];
  for (const name of ['presets.changed', 'vstCatalog.changed'])
    h.engine.on(name, (data) => events.push({ name, data }));
  const created = await h.call('POST', '/api/presets', { name: 'P' });
  assert.equal(created.status, 201);
  assert.deepEqual(events.at(-1), { name: 'presets.changed', data: { id: created.body.id, revision: 1 } });
  await h.call('DELETE', '/api/presets/' + created.body.id);
  assert.deepEqual(events.at(-1).data, { id: created.body.id, revision: 2, removed: true });
  h.engine.vstCatalog.configure({ directories: [], blacklist: [] });
  assert.equal(events.at(-1).name, 'vstCatalog.changed');
  assert.equal(events.at(-1).data.scanning, false);
});

test('GET /api/routing : le moteur lit le routage ou répond une erreur du contrat', async (t) => {
  const { startHarness } = await import('./helpers/api-harness.js');
  const h = await startHarness();
  t.after(() => h.close());
  const res = await h.call('GET', '/api/routing');
  if (res.status === 200) assert.ok('state' in res.body && 'processId' in res.body);
  else {
    assert.equal(res.status, 503);
    assert.equal(res.body.error.code, 'ENGINE_NOT_READY');
  }
});

test('dspVariants.changed : copie, modification et suppression d’une variante s’annoncent', async (t) => {
  const { startHarness } = await import('./helpers/api-harness.js');
  const h = await startHarness();
  t.after(() => h.close());
  const events = [];
  h.engine.on('dspVariants.changed', (data) => events.push(data));
  const natives = await h.call('GET', '/api/processing-variants?scope=source&stage=hp');
  assert.equal(natives.status, 200);
  const created = await h.call('POST', '/api/processing-variants', { variantId: natives.body[0].id, name: 'Copie' });
  assert.equal(created.status, 201, JSON.stringify(created.body));
  assert.deepEqual(events.at(-1), {
    id: 'source.hp',
    revision: 1,
    variantId: created.body.id,
    label: 'Copie',
    category: undefined,
  });
  assert.equal((await h.call('PATCH', '/api/processing-variants/' + created.body.id, { note: 'n' })).status, 200);
  assert.equal(events.at(-1).revision, 2);
  assert.equal((await h.call('DELETE', '/api/processing-variants/' + created.body.id)).status, 204);
  assert.deepEqual(events.at(-1), { id: 'source.hp', revision: 3, variantId: created.body.id, removed: true });
});
