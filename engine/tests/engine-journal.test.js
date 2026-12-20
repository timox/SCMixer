import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { EngineJournal, JOURNAL_CAPACITY } from '../src/runtime/engine-journal.js';
import { ProcessSupervisor } from '../src/runtime/process-supervisor.js';

test('journal : une entrée par ligne non vide, lecture après un numéro, capacité bornée', () => {
  const seen = [];
  const journal = new EngineJournal({ onLine: (line) => seen.push(line.text) });
  journal.append('service', 'a\r\n\nb');
  assert.deepEqual(seen, ['a', 'b']);
  assert.deepEqual(
    journal.read(1).lines.map((l) => l.text),
    ['b'],
  );
  for (let i = 0; i < JOURNAL_CAPACITY; i += 1) journal.append('stdout', `l${i}`);
  const { lines, lastSeq } = journal.read();
  assert.equal(lines.length, JOURNAL_CAPACITY);
  assert.equal(lastSeq, JOURNAL_CAPACITY + 2);
  assert.equal(lines[0].seq, 3);
});

test('journal : chaque démarrage ouvre un bloc horodaté dans le fichier', (t) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'mx-journal-'));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const logFile = path.join(dir, 'logs', 'sclang.log');
  const journal = new EngineJournal({ logFile });
  const write = journal.openRun();
  write('stdout', 'bonjour');
  write('stderr', 'erreur');
  const text = fs.readFileSync(logFile, 'utf8');
  assert.match(text, /===== .* démarrage du moteur =====\nbonjour\n\[stderr\] erreur\n/);
  assert.equal(journal.read().lines.length, 2);
});

test('superviseur : inscription au registre, oubli après arrêt, surveillance désactivable', () => {
  const rows = new Map();
  const registry = {
    add: (entry) => rows.set(entry.pid, entry),
    remove: (pid) => rows.delete(pid),
  };
  const supervisor = new ProcessSupervisor({ registry, isAlive: () => true, kill: () => {} });
  const procs = [];
  supervisor.register(procs, { role: 'sclang', pid: 10, command: 'sclang.exe' });
  assert.equal(procs.length, 1);
  assert.equal(rows.get(10).ownerPid, process.pid);
  supervisor.forget(procs);
  assert.equal(rows.size, 0);
  assert.equal(
    supervisor.watch(
      10,
      0,
      () => true,
      () => {},
    ),
    null,
  );
});

test('journal : erreur disque visible une fois, lignes en mémoire et reprise', (t) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'mx-journal-'));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const logFile = path.join(dir, 'sclang.log');
  fs.mkdirSync(logFile);
  const journal = new EngineJournal({ logFile });
  const write = journal.openRun();
  write('stdout', 'test');
  write('stdout', 'suite');
  const { lines } = journal.read();
  assert.equal(lines.length, 3);
  assert.match(lines[0].text, /Journal disque indisponible/);
  assert.equal(lines[0].stream, 'stderr');
  assert.equal(lines[2].text, 'suite');
  fs.rmdirSync(logFile);
  write('stdout', 'après');
  assert.match(journal.read(3).lines[0].text, /reprise/);
  assert.equal(fs.readFileSync(logFile, 'utf8'), 'après\n');
});
