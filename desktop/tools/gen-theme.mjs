import {readFile, writeFile} from 'node:fs/promises';

const root = new URL('../', import.meta.url);
const tokens = JSON.parse(await readFile(new URL('design/tokens.json', root), 'utf8'));
const lines = [
    '// Généré depuis design/tokens.json — ne pas éditer',
    'pragma Singleton',
    'import QtQml',
    'import "ValueFormat.js" as Format',
    '',
    'QtObject {',
    '    id: theme',
    '    property string density: "compact"',
];
const declared = new Set();
const resolved = new Map();
for (const family of ['color', 'type', 'spacing', 'radius', 'size', 'glyph']) {
    for (let {name, value, usage} of tokens[family]) {
        if (!/^[a-z][A-Za-z0-9]*$/.test(name) || !usage || declared.has(name))
            throw new Error('Jeton invalide ou dupliqué : ' + name);
        // Teinte dérivée : {"base": "<jeton couleur>", "alpha": coefficient} devient #AARRGGBB ;
        // avec "over": "<jeton couleur>", la teinte est mélangée à ce fond et reste opaque (#RRGGBB).
        if (value && typeof value === 'object' && 'base' in value) {
            const base = resolved.get(value.base);
            const over = value.over === undefined ? null : resolved.get(value.over);
            const opaque = /^#[0-9a-fA-F]{6}$/;
            if (!opaque.test(base ?? '') || !(value.alpha > 0 && value.alpha < 1) || (over !== null && !opaque.test(over ?? '')))
                throw new Error('Teinte dérivée invalide : ' + name);
            const channel = (hex, i) => parseInt(hex.slice(1 + 2 * i, 3 + 2 * i), 16);
            value = over === null
                ? '#' + Math.round(value.alpha * 255).toString(16).padStart(2, '0') + base.slice(1)
                : '#' + [0, 1, 2].map(i => Math.round(value.alpha * channel(base, i) + (1 - value.alpha) * channel(over, i))
                    .toString(16).padStart(2, '0')).join('');
        }
        const reference = typeof value === 'string' && /^\{(\w+)\}$/.exec(value);
        if (reference && !declared.has(reference[1]))
            throw new Error('Référence inconnue : ' + value);
        resolved.set(name, reference ? resolved.get(reference[1]) : value);
        const type = typeof value === 'number' ? (Number.isInteger(value) ? 'int' : 'real') : typeof value === 'object' ? 'var' : 'string';
        const expr = reference ? reference[1] : JSON.stringify(value);
        // En QML, onX: est interprété comme un gestionnaire de signal dans une affectation.
        const property = /^on[A-Z]/.test(name) ? 'value' + name[0].toUpperCase() + name.slice(1) : name;
        if (property !== name) lines.push('    readonly property alias ' + name + ': theme.' + property);
        lines.push('    readonly property ' + type + ' ' + property + ': ' + (type === 'var' ? '(' + expr + ')' : expr));
        declared.add(name);
    }
}
lines.push('', '    function graphBadgeKind(kind) {',
    '        return Object.prototype.hasOwnProperty.call(graphBadgeKinds, kind) ? kind : "synth"',
    '    }', '', '    function formatValue(value, unit, step) { return Format.formatValue(value, unit, step) }',
    '    function decimal(value, digits) { return Format.decimal(value, digits) }',
    '    function formatBalance(value) { return Format.formatBalance(value) }',
    '    function parseHz(text) { return Format.parseHz(text) }',
    '    function parseCuts(text) { return Format.parseCuts(text) }', '}', '');
await writeFile(new URL('qml/theme/Theme.qml', root), lines.join('\n'), 'utf8');

