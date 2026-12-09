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
    ['textPrimary', 'bgSurface', 4.5], ['textSecondary', 'bgSurface', 4.5], ['textMuted', 'bgSurface', 4.5],
    ['textPrimary', 'bgPanel', 4.5], ['textSecondary', 'bgPanel', 4.5], ['textMuted', 'bgPanel', 4.5],
    ['textSecondary', 'bgRaised', 4.5], ['textMuted', 'bgSubtle', 4.5], ['textStrong', 'bgSurface', 4.5],
    ['onAccent', 'accent', 4.5], ['accent', 'bgPanel', 3], ['controlBorder', 'bgSurface', 3],
    ['controlBorder', 'bgRaised', 3], ['mute', 'bgSurface', 4.5],
    ['stateDangerText', 'dangerBg', 4.5], ['warn', 'cautionBg', 4.5],
    ['stateDangerText', 'bgSurface', 4.5], ['actionBorder', 'bgRaised', 3]
]) {
    test(front + ' / ' + back, () => {
        const [low, high] = [front, back].map(luminance).sort((a, b) => a - b);
        assert.ok((high + 0.05) / (low + 0.05) >= minimum);
    });
}
