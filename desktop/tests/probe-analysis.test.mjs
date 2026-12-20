import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
const source = fs.readFileSync(new URL('../qml/panels/ProbeAnalysis.js',import.meta.url),'utf8').replace('.pragma library','');
const accumulate = Function(source+'\nreturn accumulate')();
test('CLIP distingue fenêtres, séries et crête inter-échantillons',()=>{
    const s = [{peakDb:-1,truePeakDbtp:0.2},{peakDb:0},{peakDb:2},{},{peakDb:0,truePeakDbtp:0}].reduce(accumulate,null);
    assert.deepEqual([s.windows,s.clips,s.episodes,s.overs,s.trueWindows,s.maxDb,s.maxTp],[4,3,2,1,2,2,0.2]);
});
const {compareBands,bandFeatures}=Function(source+'\nreturn {compareBands,bandFeatures}')();
test('Comparaison par tiers d’octave indépendante du gain, silence indéterminé',()=>{
    const empty=Array(31).fill(-120), a=empty.slice(), b=empty.slice();
    a[1]=-10; b[2]=-10;
    assert.equal(compareBands(a,b).percent,0);
    assert.equal(compareBands(a,empty),null);
    b[1]=-10;
    assert.equal(compareBands(a,b).percent,50);
    assert.equal(compareBands(a,a.map(v=>v-6)).percent,100);
    const f=bandFeatures(b,Array.from({length:31},(_,i)=>100*(i+1)),a);
    assert.equal(f.centroid,250);
    assert.equal(f.change,50);
});
