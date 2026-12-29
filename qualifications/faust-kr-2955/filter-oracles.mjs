import fs from 'node:fs';
import {nativeFaustEffect} from './faust-dsp.js';
for(const id of ['scvst.direct.filtre-et-niveau','scvst.direct.coupe-bande']){
 const e=nativeFaustEffect(id);
 for(const kind of ['lfo','envelope']){
  const s=fs.readFileSync(id+'/original_'+kind+'_filter.dsp','utf8');
  for(const p of e.descriptor.parameters){
   const label='"'+p.id+'" : ';
   const b=s.indexOf(label,s.indexOf('process = ' + (kind==='envelope'?'route':'[')));
   if(b<0)throw Error('missing modifier '+label);
   let start=b+label.length,depth=0,end=-1;
   for(let i=start;i<s.length;i++){
    if(s[i]==='(')depth++;
    if(s[i]===')'){depth--;if(depth===0){end=i+1;break}}
   }
   if(end<0||depth!==0)throw Error('bad modifier');
   const circuit=s.slice(start,end),base='hslider("'+p.id+'", '+p.default+', '+p.min+', '+p.max+', '+p.step+')';
   fs.writeFileSync(id+'/oracle_'+kind+'_filter_'+p.id+'.dsp','import("stdfaust.lib");\nprocess = '+(kind==='envelope'?'('+base+', _)':base)+' : '+circuit+';\n');
  }
 }
}
