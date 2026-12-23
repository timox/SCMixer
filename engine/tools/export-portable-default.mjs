// Modèle portable par défaut (experiments/qt-faust/portable/default-model.json) : le modèle Mixxx quatre platines,
// exporté comme POST /api/models/{id}/export, sans maquette ni référence. Le test portable-default.test.js vérifie
// que le fichier du dépôt suit le moteur.
import { writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { defaultPortableExport } from '../src/session/portable.js';

const target = fileURLToPath(new URL('../../experiments/qt-faust/portable/default-model.json', import.meta.url));
writeFileSync(target, JSON.stringify(defaultPortableExport(), null, 2) + '\n');
