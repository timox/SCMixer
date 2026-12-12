// Même contrôle que tst_notheme.cpp, sans Windows ni Qt : aucune couleur, taille de police ou
// rayon écrit en dur dans les QML et JS hors de qml/theme/. La CI ne lance tst_notheme que sur les PR ;
// ce garde le révèle avant le push (AGENTS.md, « Style et vérifications avant commit »).
import { readFile, readdir } from 'node:fs/promises';
import { strict as assert } from 'node:assert';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { resolve, extname, relative } from 'node:path';

const qml = fileURLToPath(new URL('../qml/', import.meta.url));
const theme = resolve(qml, 'theme');
// Expression reprise de tst_notheme.cpp : garder les deux identiques.
const literal = /(?:["']#[0-9a-fA-F]{3,8}["']|\b(?:pixelSize|radius)\s*:\s*\d|\.font\s*=\s*["'][^"'\n]*\d+px)/;

async function scan(dir, offenders) {
    for (const entry of await readdir(dir, { withFileTypes: true })) {
        const path = resolve(dir, entry.name);
        if (entry.isDirectory()) {
            if (path !== theme) await scan(path, offenders);
        } else if (['.qml', '.js'].includes(extname(path))) {
            (await readFile(path, 'utf8')).split(/\r?\n/).forEach((line, index) => {
                const match = line.match(literal);
                if (match) offenders.push(`${relative(qml, path)}:${index + 1} ${match[0]}`);
            });
        }
    }
}

test('la présentation passe par le thème (miroir de tst_notheme)', async () => {
    const offenders = [];
    await scan(qml, offenders);
    assert.deepEqual(offenders, [], 'valeurs écrites en dur :\n' + offenders.join('\n'));
});
