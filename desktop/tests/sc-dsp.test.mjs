import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';

function load(path, method) {
    const source = fs.readFileSync(new URL('../qml/' + path, import.meta.url), 'utf8');
    return Function(source.replace('.pragma library', '') + '\nreturn ' + method)();
}

test('SC-DSP : recherche et correspondance des fiches de couloir', () => {
    const catalog = JSON.parse(fs.readFileSync(new URL('fixtures/parameters.json', import.meta.url)));
    const rows = load('tabs/DspDictionary.js', 'rows');
    const implementation = load('dsp/DspSheetModel.js', 'implementation');
    const found = rows(catalog, 'SC-DSP').filter(row => row.section === 'SC-DSP');
    assert.equal(found.length, 10);
    for (const {descriptor} of found) {
        const model = implementation(descriptor, {}, null);
        assert.equal(model.label, descriptor.label);
        assert.ok(model.code);
        assert.deepEqual(descriptor.fields, []);
        for (const p of model.parameters)
            assert.ok(model.functions.some(group => group.parameters.some(a => a.controls.includes(p.name))));
    }
    assert.ok(rows(catalog, 'LeakDC').some(row => row.stage === 'sleet.dc'));
});
