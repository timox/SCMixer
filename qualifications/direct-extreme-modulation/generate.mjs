import fs from 'node:fs';
import { pathToFileURL } from 'node:url';
import path from 'node:path';
const { nativeFaustEffect, modulatedNativeFaust, nativeFaustModulation } = await import(pathToFileURL(path.join(process.env.SCMIXER_ROOT, 'engine/src/contract/faust-dsp.js')).href);
const ids=JSON.parse(fs.readFileSync(path.join(process.env.SCMIXER_ROOT,'engine/src/contract/faust-dsp.json'))).effects.filter(e=>e.id.startsWith('scvst.direct.')).map(e=>e.id);
if(ids.length!==19)throw Error('catalogue Direct');
for(const id of ids){
 const e=nativeFaustEffect(id);
 const out=new URL(id+'/',import.meta.url);
 fs.mkdirSync(out,{recursive:true});
 fs.writeFileSync(new URL('base.dsp',out),e.source);
 const parameters=e.descriptor.parameters.filter(p=>p.role!=='transport');
 const meta={id,descriptor:{...e.descriptor,parameters},plans:{}};
 for(const mode of ['lfo','envelope']){
  const sels=parameters.map((p,i)=>mode==='lfo'?{source:mode,parameter:p.id,rateHz:17+i*3}:{source:mode,parameter:p.id,attackMs:5+i,releaseMs:80+i*11});
  const m=modulatedNativeFaust(e,sels);
  if(!m)throw Error(id);
  const fields=nativeFaustModulation(e,sels).fields;
  fs.writeFileSync(new URL(mode+'.dsp',out),m.source);
  // Extract exactly the native modulator circuit from the common generator; apply it to
  // canonical base sliders, so the existing DSP can be driven by the resulting values.
  const start=m.source.indexOf('["'+sels[0].parameter+'" : ');
  const end=m.source.indexOf(' -> original.process]',start);
  const circuits=m.source.slice(start+1,end).split(/, "(?=[A-Za-z])/);
  if(start<0||end<0||circuits.length!==sels.length)throw Error('circuits');
  const definitions=circuits.map((c,i)=>{
    const p=parameters[i];
    const head=(i===0?'"':'')+p.id+'" : ';
    if(!c.startsWith(head))throw Error(c);
    const slider='hslider("'+p.id+'", '+p.default+', '+p.min+', '+p.max+', '+p.step+')';
    return '('+(mode==='envelope'?'('+slider+', _)':slider)+' : '+c.slice(head.length)+')';
  });
  const oracle='import("stdfaust.lib");\nprocess = '+(mode==='envelope'?'_ <: ':'')+definitions.join(', ')+';\n';
  fs.writeFileSync(new URL('oracle_'+mode+'.dsp',out),oracle);
  meta.plans[mode]={selections:sels,fields,descriptor:m.descriptor};
 }
 fs.writeFileSync(new URL('meta.json',out),JSON.stringify(meta,null,2));
}
