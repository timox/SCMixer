import fs from 'node:fs';
import {createHash} from 'node:crypto';
import {modulatedNativeFaust,nativeFaustEffect} from './faust-dsp.js';
for(const id of ['scvst.direct.panoramique-mobile','scvst.direct.tremolo']){
const e=nativeFaustEffect(id), p=e.descriptor.parameters.find(p=>p.id==='vitesseHz');
for(const kind of ['lfo','envelope']){
 const plan=kind==='lfo'?{source:'lfo',parameter:p.id,rateHz:17}:{source:'envelope',parameter:p.id,attackMs:10,releaseMs:100};
 for(const n of ['original','candidate']){
  const source=fs.readFileSync(e.id+'/'+n+'.dsp','utf8');
  const m=modulatedNativeFaust({...e,source,descriptor:{...e.descriptor,sourceSha256:createHash('sha256').update(source).digest('hex')}},[plan]);
  fs.writeFileSync(e.id+'/'+n+'_'+kind+'_speed.dsp',m.source);
  if(n==='original'){
   const begin=m.source.indexOf('["'+p.id+'" : ');const end=m.source.indexOf(' -> original.process]',begin);
   if(begin<0||end<0)throw Error('missing modifier');
   const circuit=m.source.slice(begin+('["'+p.id+'" : ').length,end);
   const base='hslider("'+p.id+'", '+p.default+', '+p.min+', '+p.max+', '+p.step+')';
   fs.writeFileSync(e.id+'/oracle_'+kind+'_speed.dsp','import("stdfaust.lib");\nprocess = '+(kind==='envelope'?'('+base+', _)':base)+' : '+circuit+';\n');
  }
 }
}
}
