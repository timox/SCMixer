// Script sclang des SynthDefs portables d'un modèle (experiments/qt-faust/portable/build.py).
// Usage : node engine/tools/portable-sc.mjs defs.json portable.scd dossier-synthdefs [dossier-joué]
// Chaque SynthDef est reconstruite par le moteur lui-même : nom natif vérifié, variante recompilée depuis sa formule
// validée. Le JSON du workflow ne transporte aucun code SuperCollider.
import { readFileSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { portableSynthDefScript } from '../src/session/portable-graph.js';

// Largeurs des couloirs, séparées par des virgules, pour leurs prises, sommes et sélecteurs joués par SuperCollider.
const [defsPath, scriptPath, outDir, playedDir, widths = ''] = process.argv.slice(2);
if (!defsPath || !scriptPath || !outDir) {
  console.error('Usage : node engine/tools/portable-sc.mjs defs.json portable.scd dossier-synthdefs [dossier-joué]');
  process.exit(2);
}
const defs = JSON.parse(readFileSync(defsPath, 'utf8'));
const native = [];
const script = portableSynthDefScript(
  defs,
  resolve(outDir),
  playedDir && resolve(playedDir),
  widths.split(',').filter(Boolean).map(Number),
  (index, effect) => native.push({ index, effect }),
);
writeFileSync(scriptPath, script);
for (const { index, effect } of native) {
  // The trusted catalogue owns the source and descriptor, not the exported model.
  writeFileSync(join(outDir, `d${index}.native.dsp`), effect.source, { encoding: 'utf8', flag: 'wx' });
  writeFileSync(join(outDir, `d${index}.native.json`), JSON.stringify(effect.descriptor), {
    encoding: 'utf8',
    flag: 'wx',
  });
}
