// Vérifie que la maquette n'a qu'un accès au moteur et que chaque opération citée existe dans le contrat servi.
//   node docs/maquettes/circuit-api/verifier.mjs
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { startHarness } from '../../../engine/tests/helpers/api-harness.js';

const lire = (nom) => readFile(new URL(nom, import.meta.url), 'utf8');
const source = await lire('maquette.js');
for (const nom of ['maquette.js', 'graphe.js', 'index.html'])
  assert.doesNotMatch(
    await lire(nom),
    /\bfetch\s*\(|\bWebSocket\b|XMLHttpRequest|sendBeacon|localStorage|sessionStorage|indexedDB/,
    nom + ' : seul api.js parle au moteur, et rien n’est conservé dans la fenêtre',
  );
const table = /const OP = \{([\s\S]*?)\n\};/.exec(source)[1];
const citees = [...table.matchAll(/: '([^']+)'/g)].map((m) => m[1]);
assert.doesNotMatch(source.replace(table, ''), /\/api\//, 'maquette.js : aucune adresse hors de la table OP');

const h = await startHarness({ running: false });
const { paths } = (await h.call('GET', '/api/openapi.json')).body;
await h.close();
const publiees = new Set(
  Object.entries(paths).flatMap(([chemin, methodes]) =>
    Object.entries(methodes).map(([methode, o]) => o.operationId ?? methode.toUpperCase() + ' ' + chemin),
  ),
);
assert.deepEqual(
  citees.filter((id) => !publiees.has(id)),
  [],
  'opérations absentes du contrat',
);
console.log(citees.length + ' opérations citées, toutes publiées par le contrat.');
