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
    for(const {id,name,firstChannel,width} of state.sources){
        const r=await h.call('POST','/api/sources',{name,firstChannel,width});
        if(r.status>=300)throw new Error(JSON.stringify(r));
    }
    const dir=resolve(process.argv[2]);
    const env={...process.env,SCMIXER_ENGINE_URL:h.base,QT_QPA_FONTDIR:'C:/Windows/Fonts',QT_QUICK_CONTROLS_STYLE:'Basic',QT_SCALE_FACTOR:'1',QT_QPA_PLATFORM:'offscreen',QT_QUICK_BACKEND:'software'};
    const app=spawn(resolve('desktop/build/mingw/scmixer.exe'),['--capture',dir],{env,stdio:'inherit'});
    const code=await new Promise((ok,fail)=>{app.once('exit',ok);app.once('error',fail)});
    if(code!==0)throw new Error('Sortie Qt '+code);
    const files=(await fs.readdir(dir)).filter(f=>f.endsWith('.png'));
    if(!files.includes('01-console.png')||!files.some(f=>f.includes('master-compressor')))throw new Error('Parcours incomplet');
    console.log(files.length+' captures écrites');
} finally { await h.close();driver.close(); }

