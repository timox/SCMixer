import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import assert from 'node:assert/strict';

const { color } = JSON.parse(readFileSync(new URL('../design/tokens.json', import.meta.url)));
const colors = Object.fromEntries(color.map(({name, value}) => [name, value]));

function luminance(name) {
    const value = colors[name];
    if (value.startsWith('{')) return luminance(value.slice(1, -1));
    const [r, g, b] = value.slice(1).match(/../g).map(hex => parseInt(hex, 16) / 255)
        .map(n => n <= 0.04045 ? n / 12.92 : ((n + 0.055) / 1.055) ** 2.4);
    return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

for (const [front, back, minimum] of [
    ['text', 'panel', 4.5], ['dim', 'panel2', 4.5], ['title', 'panel', 4.5],
    ['stateDangerText', 'dangerBg', 4.5], ['warn', 'cautionBg', 4.5],
    ['stateDangerText', 'panel', 4.5], ['controlBorder', 'panel', 3], ['controlBorder', 'panel2', 3],
    ['onAccent', 'accent', 4.5], ['actionBorder', 'panel2', 3]
]) {
    test(front + ' / ' + back, () => {
        const [low, high] = [front, back].map(luminance).sort((a, b) => a - b);
        assert.ok((high + 0.05) / (low + 0.05) >= minimum);
    });
}
