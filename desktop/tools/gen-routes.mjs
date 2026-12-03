import { readFile, writeFile } from 'node:fs/promises';
import { createRequire } from 'node:module';

const engine = new URL('../../engine/', import.meta.url);
const { parse } = createRequire(new URL('package.json', engine))('yaml');
const spec = parse(await readFile(new URL('openapi.yaml', engine), 'utf8'));
const output = new URL('../src/ApiRoutes.h', import.meta.url);
const verbs = new Set(['get', 'put', 'patch', 'post', 'delete', 'head', 'options', 'trace']);
const names = new Set();
const lines = ['// Généré depuis engine/openapi.yaml par desktop/tools/gen-routes.mjs.',
    '#pragma once', '#include <QString>', '#include <QUrl>', '', 'namespace ApiRoutes {',
    'struct Operation { QString method; QString path; };', ''];
const upper = word => word[0].toUpperCase() + word.slice(1);
for (const [path, entry] of Object.entries(spec.paths)) {
    const parts = path.split('/').slice(2);
    for (const [verb, operation] of Object.entries(entry)) {
        if (!verbs.has(verb)) continue;
        const name = operation.operationId || verb + parts.map(part => part.startsWith('{')
            ? 'By' + upper(part.slice(1, -1)) : part.split(/[-.]/).map(upper).join('')).join('');
        if (!/^[a-zA-Z_]\w*$/.test(name) || names.has(name)) throw new Error('Nom C++ ambigu : ' + name);
        names.add(name);
        const params = [...(entry.parameters || []), ...(operation.parameters || [])]
            .map(p => p.$ref ? spec.components.parameters[p.$ref.split('/').at(-1)] : p);
        const args = [];
        const chunks = path.split(/(\{\w+\})/).filter(Boolean).map(part => {
            if (!part.startsWith('{')) return 'QStringLiteral(' + JSON.stringify(part) + ')';
            const key = part.slice(1,-1);
            const param = params.findLast(p => p.in === 'path' && p.name === key);
            if (param?.schema?.type === 'string') {
                args.push('const QString &' + key);
                return 'QString::fromLatin1(QUrl::toPercentEncoding(' + key + '))';
            }
            if (param?.schema?.type === 'integer') {
                args.push('qint64 ' + key);
                return 'QString::number(' + key + ')';
            }
            throw new Error('Type de paramètre inconnu : ' + path + ' ' + key);
        });
        lines.push('inline Operation ' + name + '(' + args.join(', ') + ')', '{',
            '    return {QStringLiteral("' + verb.toUpperCase() + '"), ' + chunks.join(' + ') + '};', '}', '');
    }
}
const beforeStage = spec.paths['/api/sources/{id}/inserts/{instanceId}'].put.requestBody
    .content['application/json'].schema.properties.beforeStage.const;
if (typeof beforeStage !== 'string') throw new Error('Position des inserts VST3 absente du contrat.');
lines.push('inline QString vstBeforeStage() { return QStringLiteral(' + JSON.stringify(beforeStage) + '); }',
    '} // namespace ApiRoutes', '');
const generated = lines.join('\n');
if (process.argv.includes('--check')) {
    if ((await readFile(output,'utf8')).replaceAll('\r\n','\n') !== generated)
        throw new Error('ApiRoutes.h doit être régénéré.');
} else {
    await writeFile(output, generated);
}
console.log(names.size + ' opérations OpenAPI.');
