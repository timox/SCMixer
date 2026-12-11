import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { SessionStore } from '../src/session/session-store.js';
import { emptySession, addSource } from '../src/session/session-model.js';
import { SOURCE_GRAPH_ORDER, OUTPUT_GRAPH_ORDER } from '../src/contract/chains.js';

const tmp = () => fs.mkdtempSync(path.join(os.tmpdir(), 'sess-'));
const withDir = (fn) => () => {
  const dir = tmp();
  try {
    fn(dir);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
};

test(
  'absent : session vide',
  withDir((dir) => {
    assert.deepEqual(new SessionStore(dir).load(), emptySession());
  }),
);

for (const version of [1, 2, 3, 4]) {
  test(
    `session version ${version} : supprimée, session vide et message pour le journal`,
    withDir((dir) => {
      const file = path.join(dir, 'session.json');
      const { session } = addSource(emptySession(), { name: 'Deck', firstChannel: 3, width: 2 });
      fs.writeFileSync(file, JSON.stringify({ ...session, version }));
      const store = new SessionStore(dir);
      assert.deepEqual(store.load(), emptySession());
      assert.equal(fs.existsSync(file), false);
      assert.match(store.discarded, new RegExp(`version ${version} supprimée`));
    }),
  );
}

test(
  'les traitements sont enregistrés dans les couloirs, sans vues dérivées',
  withDir((dir) => {
    const store = new SessionStore(dir);
    const { session } = addSource(emptySession(), { name: 'Deck', firstChannel: 3, width: 2 });
    store.save(session);
    const raw = JSON.parse(fs.readFileSync(path.join(dir, 'session.json'), 'utf8'));
    assert.equal(raw.version, 5);
    assert.equal('outputs' in raw, false);
    assert.equal('processing' in raw.sources[0], false);
    const [source, master, cue] = raw.lanes;
    assert.deepEqual(
      source.steps.map((step) => step.stage),
      SOURCE_GRAPH_ORDER,
    );
    for (const output of [master, cue])
      assert.deepEqual(
        output.steps.map((step) => step.stage),
        OUTPUT_GRAPH_ORDER,
      );
    assert.equal(store.discarded, null);
  }),
);

test(
  'save puis load : deepEqual',
  withDir((dir) => {
    const store = new SessionStore(path.join(dir, 'sous', 'dossier'));
    const { session } = addSource(emptySession(), { name: 'A', firstChannel: 1, width: 2 });
    store.save(session);
    assert.deepEqual(store.load(), session);
  }),
);

test(
  'réglages d’étape fixe : valeurs par défaut complétées au chargement, réglage invalide refusé',
  withDir((dir) => {
    const store = new SessionStore(dir);
    const file = path.join(dir, 'session.json');
    const { session } = addSource(emptySession(), { firstChannel: 1, width: 8 });
    store.save(session);
    const raw = JSON.parse(fs.readFileSync(file, 'utf8'));
    delete raw.lanes[0].steps.find((s) => s.stage === 'mix').settings.useSplay;
    fs.writeFileSync(file, JSON.stringify(raw));
    assert.equal(store.load().sources[0].processing.mix.useSplay, false);
    raw.lanes[0].steps.find((s) => s.stage === 'mix').settings.volume = 'fort';
    fs.writeFileSync(file, JSON.stringify(raw));
    assert.throws(
      () => store.load(),
      (e) => e.message.includes(file),
    );
  }),
);

test(
  'JSON tronque : load leve et le fichier reste identique',
  withDir((dir) => {
    const file = path.join(dir, 'session.json');
    fs.writeFileSync(file, JSON.stringify(emptySession()).slice(0, 40));
    const before = fs.readFileSync(file);
    assert.throws(
      () => new SessionStore(dir).load(),
      (e) => e.message.includes(file),
    );
    assert.ok(before.equals(fs.readFileSync(file)));
  }),
);

test(
  'version future : refus',
  withDir((dir) => {
    const file = path.join(dir, 'session.json');
    fs.writeFileSync(file, JSON.stringify({ ...emptySession(), version: 6 }));
    assert.throws(
      () => new SessionStore(dir).load(),
      (e) => e.message.includes(file),
    );
  }),
);

test(
  'schema invalide : refus',
  withDir((dir) => {
    const file = path.join(dir, 'session.json');
    fs.writeFileSync(file, '{"version":5}');
    assert.throws(
      () => new SessionStore(dir).load(),
      (e) => e.message.includes(file),
    );
  }),
);

test(
  'aucun .tmp ne subsiste apres save',
  withDir((dir) => {
    const store = new SessionStore(dir);
    store.save(emptySession());
    store.save(emptySession());
    assert.deepEqual(fs.readdirSync(dir), ['session.json']);
  }),
);
