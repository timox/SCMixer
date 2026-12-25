// Script sclang des SynthDefs portables d'un modèle (experiments/qt-faust/portable/build.py).
// Usage : node engine/tools/portable-sc.mjs defs.json portable.scd dossier-synthdefs [dossier-joué]
// Chaque SynthDef est reconstruite par le moteur lui-même : nom natif vérifié, variante recompilée depuis sa formule
// validée. Le JSON du workflow ne transporte aucun code SuperCollider.
import { readFileSync, writeFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { portableSynthDefScript } from '../src/session/portable-graph.js';

// Largeurs des couloirs, séparées par des virgules, pour leurs prises, sommes et sélecteurs joués par SuperCollider.
const [defsPath, scriptPath, outDir, playedDir, widths = ''] = process.argv.slice(2);
if (!defsPath || !scriptPath || !outDir) {
  console.error('Usage : node engine/tools/portable-sc.mjs defs.json portable.scd dossier-synthdefs [dossier-joué]');
  process.exit(2);
}
const defs = JSON.parse(readFileSync(defsPath, 'utf8'));
writeFileSync(
  scriptPath,
  portableSynthDefScript(
    defs,
    resolve(outDir),
    playedDir && resolve(playedDir),
    widths.split(',').filter(Boolean).map(Number),
  ),
);
