import {writeFile} from 'node:fs/promises';
import {startHarness} from '../../../engine/tests/helpers/api-harness.js';

const h = await startHarness();
try {
    async function call(method,path,body) {
        const response = await h.call(method,'/api/'+path,body);
        if (response.status >= 400) throw new Error(JSON.stringify(response.body));
        return response.body;
    }
    await call('POST','sources',{firstChannel:1,width:2});
    const lanes = await call('GET','lanes');
    let source = lanes.find(l=>l.kind==='source');
    const master = lanes.find(l=>l.outputId==='master');
    const after = source.steps.find(s=>s.stage==='eq').id;
    const insert = body => call('POST','lanes/'+source.id+'/steps',{revision:source.revision,...body});
    source = (await insert({type:'splitter',after})).lane;
    const split = source.steps.find(s=>s.type==='splitter');
    source = (await insert({type:'processing',stage:'hp',bandId:split.bands[1].id})).lane;
    const dest = {kind:'lane',laneId:master.id,levelDb:0,mute:false};
    const channelMap = [{from:1,to:1},{from:2,to:2}];
    const bus = await call('POST','lanes',{name:'Retour stéréo',width:2,destinations:[{...dest,channelMap}]});
    await call('PUT','lanes/'+source.id+'/destinations',[dest,{...dest,laneId:bus.id,channelMap}]);
    const snapshot = {lanes:await call('GET','lanes'),limits:await call('GET','lanes/limits')};
    await writeFile(new URL('couloirs.js',import.meta.url),'.pragma library\nconst snapshot = '+JSON.stringify(snapshot)+'\n');
} finally { await h.close(); }
