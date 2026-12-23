// Writes the controls of the output equalizer used by the portable generator (Faust sliders and validation).
// Usage : node engine/tools/export-portable-eq.mjs [--check]
import { readFile, writeFile } from 'node:fs/promises';
import { portableEqContract } from '../src/session/portable-eq.js';

const target = new URL('../src/contract/portable-eq.json', import.meta.url);
const text = JSON.stringify(portableEqContract(), null, 2) + '\n';
if (process.argv.includes('--check')) {
  if ((await readFile(target, 'utf8')) !== text) {
    console.error('portable-eq.json est périmé : lancez node engine/tools/export-portable-eq.mjs');
    process.exit(1);
  }
} else await writeFile(target, text);
