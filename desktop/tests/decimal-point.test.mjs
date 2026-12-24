// Point décimal dans toute l'interface (décision du 24 décembre 2026) : un nombre passe par Theme.decimal ou
// Theme.formatValue. Qt.locale() suit la langue de Windows et remettrait la virgule ; seules les dates s'en servent.
import { readFile, readdir } from 'node:fs/promises';
import { strict as assert } from 'node:assert';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { resolve, extname, relative } from 'node:path';

const root = fileURLToPath(new URL('../', import.meta.url));
const comma = /replace\(\s*(?:"\."|'\.'|\/\\\.\/g?)\s*,\s*["'],["']\s*\)/;
const localized = /toLocaleString\(|\bQLocale\b|%L\d/;
const typed = /["'`][^"'`]*\d,\d+ ?(?:k\b|kHz|Hz|dB|ms|s\b|Mo\b|%)/;

async function* sources(dir) {
    for (const entry of await readdir(dir, { withFileTypes: true })) {
        const path = resolve(dir, entry.name);
        if (entry.isDirectory()) yield* sources(path);
        else if (['.qml', '.js', '.h', '.cpp'].includes(extname(path))) yield path;
    }
}

test('aucun nombre affiché avec une virgule décimale', async () => {
    const offenders = [];
    for (const dir of ['qml', 'src', '../experiments/qt-faust/portable'])
        for await (const path of sources(resolve(root, dir)))
            (await readFile(path, 'utf8')).split(/\r?\n/).forEach((line, index) => {
                const date = /new Date\(/.test(line);
                if (comma.test(line) || typed.test(line) || (localized.test(line) && !date))
                    offenders.push(`${relative(root, path)}:${index + 1} ${line.trim()}`);
            });
    assert.deepEqual(offenders, [], 'virgule décimale possible :\n' + offenders.join('\n'));
});
