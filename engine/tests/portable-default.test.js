import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { defaultPortableExport } from '../src/session/portable.js';

// Les identifiants d'étape sont tirés au hasard à chaque création de session : le portable ne les lit pas.
const withoutStepIds = (model) =>
  JSON.parse(JSON.stringify(model), (key, value) => (key === 'id' && /^step-/.test(value) ? undefined : value));

test('modèle portable par défaut : le fichier du dépôt suit le moteur (node engine/tools/export-portable-default.mjs)', () => {
  const file = new URL('../../experiments/qt-faust/portable/default-model.json', import.meta.url);
  assert.deepEqual(withoutStepIds(JSON.parse(fs.readFileSync(file, 'utf8'))), withoutStepIds(defaultPortableExport()));
});
