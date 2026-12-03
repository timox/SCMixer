import { readFile, readdir } from 'node:fs/promises';
import { strict as assert } from 'node:assert';
import { fileURLToPath } from 'node:url';
import { resolve, extname } from 'node:path';
import { execFileSync } from 'node:child_process';

const desktop = fileURLToPath(new URL('../', import.meta.url));
// Vérifie toutes les opérations générées contre la spécification courante.
execFileSync(process.execPath, [resolve(desktop, 'tools/gen-routes.mjs'), '--check'], { stdio: 'inherit' });

async function inspect(dir) {
    for (const entry of await readdir(dir, { withFileTypes: true })) {
        const path = resolve(dir, entry.name);
        if (entry.isDirectory()) {
            await inspect(path);
        } else if (['.js', '.qml'].includes(extname(path))) {
            const lines = (await readFile(path, 'utf8')).split(/\r?\n/);
            lines.forEach((line, index) => {
                if (line.trimStart().startsWith('//')) return;
                if (/^(Graph|Signal)/.test(entry.name) && dir === resolve(desktop, 'qml/panels')) {
                    const location = path + ':' + (index + 1);
                    assert.doesNotMatch(line, /["'](?:master|cue|eq|inputCompressor|smoothing|bandCompressor|vstReturn)["']|\bmx_\w+/,
                        location + ' : utiliser les identités et les indices publiés');
                    assert.doesNotMatch(line, /\b(?:width|height|radius|padding|spacing|pixelSize):\s*[1-9]\d*/,
                        location + ' : utiliser les dimensions du thème');
                }
                assert.doesNotMatch(line, /\/api\/|\b(?:Api|client)\s*\??\.\s*(?:get|put|post|patch|patchStage|del|getLatest)\s*\(|\bXMLHttpRequest\b/,
                    path + ':' + (index + 1) + ' : le transport appartient aux ressources C++');
            });
        }
    }
}
await inspect(resolve(desktop, 'qml'));
