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
    const found = rows(catalog, 'SC-DSP').filter(row => row.section.startsWith('SC-DSP · '));
    assert.equal(found.length, 44);
    assert.ok(rows(catalog, 'Tremolo').some(row => row.stage === 'scmixer.tremolo'));
    assert.equal(new Set(found.map(r => r.section)).size, 7);
    assert.ok(rows(catalog,'filtres').some(r => r.stage === 'gfx.rlpf'));
    const effect = found[0].descriptor.effect;
    const copy = {id:'copy', name:'Ma copie', formula:'dry', originEffectId:effect.variantId};
    assert.equal(rows(catalog,copy.name,[copy]).length,0);
    const [published] = rows(catalog,copy.name,[{...copy,published:true}]);
    assert.equal(published.section,found[0].section);
    assert.equal(published.descriptor.implementation.code,copy.formula);
    assert.deepEqual(published.descriptor.implementation.functions,[]);
    const entry = {id:'lp',name:'Filtre perso',published:true,scope:'source',stage:'lp',model:'LPF'};
    const [personal] = rows(catalog,entry.name,[entry]);
    assert.ok(personal.descriptor.fields.some(f=>f.key==='freq'));
    assert.ok(!personal.descriptor.fields.some(f=>f.key==='q'));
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

test('SC-DSP : les arguments de l’aide locale retrouvent les commandes', () => {
    const sheets = Object.values(JSON.parse(fs.readFileSync(new URL('fixtures/parameters.json', import.meta.url))).source.lp.scDsp);
    const labels = load('dsp/DspSheetModel.js', 'controlLabels');
    const docs = load('dsp/DspSheetModel.js', 'linkedDocs');
    for (const [id, name, argument, key] of [
        ['gfx.lpf', 'LPF', 'freq', 'hz'], ['gfx.rhpf', 'RHPF', 'rq', 'resQ'],
        ['gfx.rlpf', 'RLPF', 'mul', 'levelDb'], ['sleet.ring', 'SinOsc', 'freq', 'ringf'],
        ['sleet.bitcrush', 'SimpleNumber', 'aNumber', 'crush'], ['sleet.shaper', 'LeakDC', 'in', 'shape']
    ]) {
        const sheet = sheets.find(s => s.id === id);
        assert.deepEqual(labels(sheet.functions, [], name, argument), [key]);
    }
    for (const [id, method] of [['gfx.soft', 'softclip'], ['gfx.tanh', 'tanh']]) {
        const sheet = sheets.find(s => s.id === id);
        assert.deepEqual(sheet.calls.map(c => c.name), ['AbstractFunction.' + method, 'UGen.lincurve']);
        assert.deepEqual(docs(sheet.calls, []).map(d => d.name), ['AbstractFunction', 'UGen']);
        assert.deepEqual(labels(sheet.functions, [], 'AbstractFunction', 'this'), ['drive', 'bias']);
    }
});
