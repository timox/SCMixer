import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
const source = fs.readFileSync(new URL('../qml/panels/ProbeAnalysis.js',import.meta.url),'utf8').replace('.pragma library','');
const accumulate = Function(source+'\nreturn accumulate')();
test('CLIP distingue fenêtres, séries et crête inter-échantillons',()=>{
    const s = [{peakDb:-1,truePeakDbtp:0.2},{peakDb:0},{peakDb:2},{},{peakDb:0,truePeakDbtp:0}].reduce(accumulate,null);
    assert.deepEqual([s.windows,s.clips,s.episodes,s.overs,s.trueWindows,s.maxDb,s.maxTp],[4,3,2,1,2,2,0.2]);
});
