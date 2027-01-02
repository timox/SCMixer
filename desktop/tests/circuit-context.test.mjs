import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';

const source = await readFile(new URL('../qml/panels/CircuitObjects.js', import.meta.url), 'utf8');
const {beforeAnchor, dryAnchors, removableBus} = new Function('qsTr', source.replace(/^\.pragma library\s*/, '') +
    '\nreturn {beforeAnchor,dryAnchors,removableBus}')(s => Object.assign(new String(s), {arg: value => s.replace('%1', value)}));
const port = (id, direction) => ({id, direction});
const item = (id, extra = {}) => ({id, ports:[port('main','input'),port('out','output')], ...extra});
const ref = (objectId, portId = 'out') => ({objectId,portId});
const link = (source, destination, operation = 'series') => ({source,destination,operation});
const bus = item('bus');
const a = item('a');
const split = item('split', {ports:[port('main','input'),port('low','output'),port('high','output')],
    splitter:{bands:[{portId:'low'},{portId:'high'}]}});
const low = item('low-effect');
const high = item('high-effect');
const sum = item('sum', {ports:[port('low','input'),port('high','input'),port('out','output')],sum:{splitterId:'split'}});
const b = item('b');
const circuit = {input:item('input'),output:[item('output')],componentDefinitions:[],
    processingGraph:{routing:[bus],components:[a,split,low,high,sum,b],connections:[
        link(ref('input','main'),ref('bus','main'),'route'),
        link(ref('bus'),ref('a','main')),link(ref('a'),ref('split','main')),
        link(ref('split','low'),ref('low-effect','main')),link(ref('split','high'),ref('high-effect','main')),
        link(ref('low-effect'),ref('sum','low'),'sum'),link(ref('high-effect'),ref('sum','high'),'sum'),
        link(ref('sum'),ref('b','main')),link(ref('b'),ref('output'),'route'),
    ]}};
test('insertion avant : seulement un prédécesseur série et son port exact', () => {
    assert.deepEqual(beforeAnchor(circuit,'a'),ref('bus'));
    assert.deepEqual(beforeAnchor(circuit,'low-effect'),ref('split','low'));
    assert.equal(beforeAnchor(circuit,'sum'),null);
    assert.equal(beforeAnchor(circuit,'output'),null);
    assert.equal(beforeAnchor(circuit,'bus'),null);
});
test('Wet/Dry : ancres du même couloir, y compris le retour du sommateur', () => {
    const refs = after => dryAnchors(circuit,after).map(a => a.ref);
    assert.deepEqual(refs(ref('low-effect')),[ref('split','low'),ref('low-effect')]);
    assert.deepEqual(refs(ref('high-effect')),[ref('split','high'),ref('high-effect')]);
    assert.deepEqual(refs(ref('b')),[ref('bus'),ref('a'),ref('sum'),ref('b')]);
    assert.deepEqual(refs(ref('input','main')),[]);
});

test('suppression : ne proposer que les bus sans traitement ni arrivée', () => {
    const empty = item('empty');
    const withEmpty = {...circuit,processingGraph:{...circuit.processingGraph,routing:[bus,empty]}};
    assert.equal(removableBus(withEmpty,'empty'),true);
    assert.equal(removableBus(withEmpty,'bus'),false);
    assert.equal(removableBus(withEmpty,'input'),false);
    assert.equal(removableBus(withEmpty,'a'),false);
});
