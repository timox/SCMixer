// Nombres (desktop/qml/theme/ValueFormat.js) : point décimal à l'affichage, point ou virgule compris à la saisie,
// coupures du répartiteur séparées par « ; » ou des espaces. Le module QML est chargé sans Qt.
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';

const source = await readFile(new URL('../qml/theme/ValueFormat.js', import.meta.url), 'utf8');
const F = new Function(source.replace(/^\.pragma library\s*/, '') + '\nreturn {formatValue, parseHz, parseCuts}')();

test('fréquence saisie : point ou virgule, suffixe k ou kHz, Hz facultatif', () => {
    assert.equal(F.parseHz('180'), 180);
    assert.equal(F.parseHz('1.5'), 1.5);
    assert.equal(F.parseHz('1.5k'), 1500);
    // Pavé numérique français : une virgule tapée est comprise.
    assert.equal(F.parseHz('1,5'), 1.5);
    assert.equal(F.parseHz('1,5k'), 1500);
    assert.equal(F.parseHz('2 kHz'), 2000);
    assert.equal(F.parseHz('3200 Hz'), 3200);
    assert.equal(F.parseHz('0,5'), 0.5);
    assert.ok(Number.isNaN(F.parseHz('abc')));
    assert.ok(Number.isNaN(F.parseHz('1,5,6')));
});

test('coupures : « ; » ou espaces entre valeurs, une virgule tapée reste décimale', () => {
    assert.deepEqual(F.parseCuts('180 ; 3200'), [180, 3200]);
    assert.deepEqual(F.parseCuts('180 3200'), [180, 3200]);
    assert.deepEqual(F.parseCuts('1,5k'), [1500]);
    assert.deepEqual(F.parseCuts('120;1,5 k ; 8k'), [120, 1500, 8000]);
    assert.deepEqual(F.parseCuts('  '), []);
    assert.ok(F.parseCuts('180 ; x').some(Number.isNaN));
    assert.ok(F.parseCuts('180;;3200').some(Number.isNaN));
    assert.ok(F.parseCuts('180;').some(Number.isNaN));
    // Ancienne saisie avec la virgule comme séparateur : « 180, » n'est pas une fréquence.
    assert.ok(F.parseCuts('180, 3200').some(Number.isNaN));
});

test('affichage : point décimal et kHz', () => {
    assert.equal(F.formatValue(1500, 'Hz', 1), '1.50 kHz');
    assert.equal(F.formatValue(-3.5, 'dB', 0.1), '-3.50 dB');
});
