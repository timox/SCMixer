import fs from 'node:fs';
import {createHash} from 'node:crypto';
import {modulatedNativeFaust,nativeFaustEffect} from './faust-dsp.js';
for(const id of ['scvst.direct.filtre-et-niveau','scvst.direct.coupe-bande']){
 const e=nativeFaustEffect(id);
 for(const kind of ['lfo','envelope']){
  const plan=e.descriptor.parameters.map((p,j)=>kind==='lfo'?{source:'lfo',parameter:p.id,rateHz:j===0?17:23}:{source:'envelope',parameter:p.id,attackMs:10,releaseMs:100});
  for(const name of ['original','candidate']){
   const source=fs.readFileSync(e.id+'/'+name+'.dsp','utf8');
   const m=modulatedNativeFaust({...e,source,descriptor:{...e.descriptor,sourceSha256:createHash('sha256').update(source).digest('hex')}},plan);
   fs.writeFileSync(e.id+'/'+name+'_'+kind+'_filter.dsp',m.source);
  }
 }
}
