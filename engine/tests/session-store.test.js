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

test(
  'migration des couloirs depuis une session v3 avec deux envois et sorties réaffectées',
  withDir((dir) => {
    const store = new SessionStore(dir);
    const { session } = addSource(emptySession(), { name: 'Deck', firstChannel: 3, width: 2 });
    delete session.lanes;
    session.sources[0].processing.mix.cue = 0.5;
    session.outputChannels = { master: 7, cue: 1 };
    store.save(session);
    const migrated = store.load();
    const [source, master, cue] = migrated.lanes;
    assert.deepEqual(
      source.steps.map((step) => step.stage),
      SOURCE_GRAPH_ORDER,
    );
    for (const step of source.steps) assert.deepEqual(step.settings, session.sources[0].processing[step.stage]);
    for (const output of [master, cue]) {
      assert.deepEqual(
        output.steps.map((step) => step.stage),
        OUTPUT_GRAPH_ORDER,
      );
      for (const step of output.steps) assert.deepEqual(step.settings, session.outputs[output.outputId][step.stage]);
      assert.deepEqual(output.destinations, [
        { kind: 'physical', firstChannel: session.outputChannels[output.outputId], width: 2 },
      ]);
    }
    assert.deepEqual(source.destinations, [
      { kind: 'lane', laneId: master.id, levelDb: 0, mute: false },
      { kind: 'lane', laneId: cue.id, levelDb: 20 * Math.log10(0.5), mute: false },
    ]);
    store.save(migrated);
    assert.deepEqual(store.load(), migrated);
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
  'mixage par source : session ancienne en somme et choix Splay conservé au rechargement',
  withDir((dir) => {
    const store = new SessionStore(dir);
    const { session } = addSource(emptySession(), { firstChannel: 1, width: 8 });
    delete session.sources[0].processing.mix.useSplay;
    fs.writeFileSync(path.join(dir, 'session.json'), JSON.stringify(session));
    const loaded = store.load();
    assert.equal(loaded.sources[0].processing.mix.useSplay, false);
    loaded.sources[0].processing.mix.useSplay = true;
    store.save(loaded);
    assert.equal(store.load().sources[0].processing.mix.useSplay, true);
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
  'version 4 : refus',
  withDir((dir) => {
    const file = path.join(dir, 'session.json');
    fs.writeFileSync(file, JSON.stringify({ ...emptySession(), version: 4 }));
    assert.throws(
      () => new SessionStore(dir).load(),
      (e) => e.message.includes(file),
    );
  }),
);

test(
  'session version 1 : refus explicite nommant le fichier, sans migration',
  withDir((dir) => {
    const file = path.join(dir, 'session.json');
    const old = {
      version: 1,
      nextSourceSeq: 1,
      audioProfile: { sampleRate: 48000, bufferFrames: 256 },
      sources: [],
      outputs: emptySession().outputs,
    };
    fs.writeFileSync(file, JSON.stringify(old));
    const before = fs.readFileSync(file);
    assert.throws(
      () => new SessionStore(dir).load(),
      (e) => e.message.includes(file) && /version 1/.test(e.message) && /TimoxVasio/.test(e.message),
    );
    assert.ok(before.equals(fs.readFileSync(file)));
  }),
);

test(
  'session version 2 : refus explicite nommant le fichier, sans migration',
  withDir((dir) => {
    const file = path.join(dir, 'session.json');
    fs.writeFileSync(file, JSON.stringify({ ...emptySession(), version: 2 }));
    const before = fs.readFileSync(file);
    assert.throws(
      () => new SessionStore(dir).load(),
      (e) =>
        e.message.includes(file) &&
        /version 2/.test(e.message) &&
        /version 3/.test(e.message) &&
        /sans migration/.test(e.message),
    );
    assert.ok(before.equals(fs.readFileSync(file)));
  }),
);

test(
  'schema invalide : refus',
  withDir((dir) => {
    const file = path.join(dir, 'session.json');
    fs.writeFileSync(file, '{"version":3}');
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
