import http from 'node:http';
import {startHarness, fakeInfo} from '../../engine/tests/helpers/api-harness.js';
import {spawn} from 'node:child_process';
import fs from 'node:fs/promises';
import {resolve} from 'node:path';
const state = JSON.parse(await fs.readFile('desktop/tests/fixtures/state.json','utf8'));
const routes=await fs.readFile('desktop/tests/fixtures/timoxvasio-state.json');
const driver=http.createServer((req,res)=>{
    if(req.url!='/api/v1/state'){res.writeHead(404).end();return}
    res.setHeader('content-type','application/json');res.end(routes);
});
await new Promise(ok=>driver.listen(0,'127.0.0.1',ok));
const apiUrl='http://127.0.0.1:'+driver.address().port;
const timoxVasio={apiUrl,prepare:async()=>({audioClock:state.engine.audioClock,info:{...fakeInfo,apiUrl}})};
const h=await startHarness({lang:{faustRMS:true},engineOptions:{timoxVasio}});
try {
    // Seuls les horodatages du journal sont figés, aux valeurs visibles dans la référence.
    const referenceTimes = ['16:35:41.530', '16:35:41.536', '16:35:41.544', '16:35:41.547'];
    const readLog = h.engine.log.bind(h.engine);
    h.engine.log = after => {
        const snapshot = readLog(after);
        for (const line of snapshot.lines) {
            const time = referenceTimes[line.seq - 1];
            if (time) line.time = line.time.slice(0, 11) + time + 'Z';
        }
        return snapshot;
    };
    for(const {id,name,firstChannel,width} of state.sources){
        const r=await h.call('POST','/api/sources',{name,firstChannel,width});
        if(r.status>=300)throw new Error(JSON.stringify(r));
    }
    const dir=resolve(process.argv[2]);
    const env={...process.env,SCMIXER_ENGINE_URL:h.base,QT_QPA_FONTDIR:'C:/Windows/Fonts',QT_QUICK_CONTROLS_STYLE:'Basic',QT_SCALE_FACTOR:'1',QT_QPA_PLATFORM:'offscreen',QT_QUICK_BACKEND:'software'};
    const appPath = resolve(process.env.SCMIXER_CAPTURE_APP || 'desktop/build/mingw/scmixer.exe');
    const geometry = process.argv[3];
    if (geometry && !/^\d+x\d+$/.test(geometry)) throw new Error('Dimensions attendues : largeurxhauteur');
    const args = geometry ? ['-qwindowgeometry', geometry, '--capture', dir] : ['--capture', dir];
    const app = spawn(appPath, args, {env, stdio:'inherit'});
    const code=await new Promise((ok,fail)=>{app.once('exit',ok);app.once('error',fail)});
    if(code!==0)throw new Error('Sortie Qt '+code);
    const files=(await fs.readdir(dir)).filter(f=>f.endsWith('.png'));
    const catalog = (await h.call('GET', '/api/parameters')).body;
    const source = (await h.call('GET', '/api/state')).body.sources[0];
    const expected = new Set(['console', 'traitements', 'presets', 'routage', 'moteur', 'journal', 'api', 'dictionnaire-dsp', 'master', 'mesures', 'vue-master']);
    for (const [prefix, scope, path] of [
        ['source', 'source', '/api/sources/' + source.id + '/processing-graph'],
        ['master', 'output', '/api/outputs/master/processing-graph'],
    ]) {
        const {status, body} = await h.call('GET', path);
        if (status !== 200 || !body.length) throw new Error('Chaîne absente : ' + path);
        for (const {stage} of body) {
            const ui = catalog[scope][stage]?.ui;
            const name = prefix + '-' + (ui?.group || stage);
            expected.add(name);
            if (scope === 'source' && ui?.page === 'eq') expected.add(name + '-fiche');
        }
    }
    const names = new Set(files.map(file => file.replace(/^\d+-/, '').replace(/\.png$/, '')));
    if (files.length !== expected.size || [...expected].some(name => !names.has(name)))
        throw new Error('Captures incomplètes ou surnuméraires : ' + files.join(', '));
    console.log(files.length+' captures écrites');
} finally { await h.close();driver.close(); }

