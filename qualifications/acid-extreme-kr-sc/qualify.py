"""One-off extension of the existing extreme-modulation probe and direct NRT renderer.
No code or pins used by the shipped system are changed."""
import os,re,json,hashlib,subprocess,concurrent.futures,sys,shutil
from pathlib import Path
import numpy as np
from scipy.io import wavfile
w=Path(__file__).resolve().parent;repo=Path(os.environ['SCMIXER_ROOT']);fc=Path(os.environ['FC_ROOT']);pluck=Path(os.environ['PLUCK_ROOT']);scvst=Path(os.environ['SCVST_ROOT']);sys.path.insert(0,str(fc));from tests.compare import score
N=96000;rate=48000;inc=Path(os.environ['FAUST_INCLUDE']);lib=Path(os.environ['FAUST_LIB']); ids=['scvst.acid13','scvst.acid18'];modes=['lfo','envelope'];expected=json.load(open(w/'expected.json'))
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
def run(cmd,log=None,env=None):
 p=subprocess.run([str(x) for x in cmd],capture_output=True,text=True,timeout=240,env=env)
 if log is not None:Path(log).write_text(p.stdout+p.stderr)
 if p.returncode:raise RuntimeError(f'{cmd} {p.returncode} {p.stdout[-800:]} {p.stderr[-800:]}')
 return p.stdout+p.stderr
def render(exe,inp,events,out,part,channels=2):
 run([exe,rate,N,inp,events,out,part,'strict']);return np.fromfile(out,dtype=np.float32).reshape(channels,N).T
def build(t):
 e,source,name,norm,root=t; d=w/e; p=d/source; h=d/(name+'.hpp'); exe=d/name;env=dict(os.environ);assert 'FAUST_OPT' not in env
 if norm:env['FAUST_OPT']='FAUST_SIG_NO_NORM'
 run(['faust','-I',root/'translator/faust','-I',lib,'-lang','cpp','-single','-ftz','2','-cn','D',p,'-o',h],d/(name+'.compile.log'),env)
 run(['g++','-std=c++17','-O2','-ffp-contract=off','-I',d,'-I',inc,'-DCLASS=D','-DHEADER="'+h.name+'"',w/'render.cpp','-o',exe],d/(name+'.cxx.log'))
 row=dict(effect=e,name=name,norm=norm,source=sha(p),hpp=sha(h),exe=sha(exe),scLib=sha(root/'translator/faust/sc.lib'));print(json.dumps(row),flush=True);return row
catalog={x['id']:x for x in json.load(open(repo/'engine/src/contract/faust-dsp.json'))['effects']};tasks=[];sclang_config=w/'sclang.yaml';sclang_config.write_text('includePaths:\n  - '+os.environ['SCMIXER_SC_CLASSLIB']+'\nexcludePaths: []\npostInlineWarnings: false\n')
for e in ids:
 d=w/e; source=scvst/catalog[e]['provenance']['path'];assert sha(source)==catalog[e]['provenance']['originalSha256'];shutil.copyfile(source,d/'effect.scd')
 run(['sclang','-D','-l',sclang_config,'--',w/'compile.scd',d,'16'],d/'compile-sc.log')
 tasks.append((e,'base.dsp','base',False,fc))
 for m in modes:
  tasks += [(e,m+'.dsp',m,False,fc),(e,'oracle_'+m+'.dsp','oracle_'+m,False,fc)]
  s=(d/(m+'.dsp')).read_text();start=s.rindex('\nprocess = ')+1;mod,n=re.subn(r'(: min\([^()]+\) : max\([^()]+\))\)',r'\1 : original.sc.a2k)',s[start:]);assert n==8;held=s[:start]+mod
  for n,norm in [('norm',False),('no-norm',True)]:
   name=m+'-'+n;path=d/(name+'.dsp');path.write_text(held);assert sha(path)==expected['heldSources'][str(path.relative_to(w))];tasks.append((e,path.name,name,norm,fc))
  if e=='scvst.acid13':tasks.append((e,m+'-norm.dsp',m+'-pluck',False,pluck))
actual={p:sha(w/p) for p in expected['sources']};assert actual==expected['sources'];(w/'source-results.json').write_text(json.dumps(actual,indent=2))
with concurrent.futures.ThreadPoolExecutor(max_workers=2) as ex:builds=list(ex.map(build,tasks))
(w/'build-results.json').write_text(json.dumps(builds,indent=2))
rows=[]
for e in ids:
 d=w/e;meta=json.load(open(d/'meta.json'));ps=meta['descriptor']['parameters'];fields=re.search(r'\{\s*\|input, (.*?)\|',(d/'effect.scd').read_text()).group(1).split(', ');assert set(fields)==set(p['id'] for p in ps);slots=fields+['unused']*(16-len(fields))+['hostBpm','hostPhase','hostPositioned']
 i=np.arange(N);t=i/rate;amp=np.where(i<8000,.1,np.where(i<32000,4.,np.where(i<64000,32.,4.)))
 inp=np.array([amp*(np.sin(2*np.pi*80*t)*.75+np.sin(2*np.pi*997*t)*.25),amp*(np.sin(2*np.pi*80*t+.3)*.65+np.sin(2*np.pi*1703*t)*.35)],dtype=np.float32);aux=np.where(i<123,0,np.where(i<72007,4*(.75+.25*np.sin(2*np.pi*113*t)),0)).astype(np.float32)
 (d/'main.f32').write_bytes(inp.tobytes());(d/'aux.f32').write_bytes(aux.tobytes());(d/'withaux.f32').write_bytes(np.vstack([inp,aux]).tobytes());wav=d/'input.wav';wavfile.write(wav,rate,inp.T)
 for m in modes:
  fieldsmod=meta['plans'][m]['fields'];events=[(0,p['id'],np.float32((p['min']+p['max'])/2)) for p in ps]
  for at,sign in [(0,0),(123,1),(24013,-1),(48023,1),(72007,0),(85003,-1)]:events.extend((at,f['id'],np.float32(sign*f['max'])) for f in fieldsmod)
  ev=d/(m+'.evt');ev.write_text(''.join(f'{at} {label} {float(v)!r}\n' for at,label,v in sorted(events,key=lambda e:e[0])));main=d/('withaux.f32' if m=='envelope' else 'main.f32');rawfile=d/(m+'.f32');oraclefile=d/(m+'-params.f32');raw=render(d/m,main,ev,rawfile,0);vals=render(d/('oracle_'+m),d/'aux.f32',ev,oraclefile,1,len(ps)).T
  # Reuse the official previous schedule/outputs, verify identities before rendering only the new SC references.
  for p,h in expected['oracleInputs'][e+'/'+m].items():assert sha(d/p)==h,(e,m,p)
  sampled=vals[:,::64];initial=[float(vals[next(j for j,p in enumerate(ps) if p['id']==k),0]) if k in fields else 0 for k in slots];plan=d/(m+'.schedule')
  with plan.open('w') as f:
   f.write(str(len(ps))+'\n')
   for p,v in zip(ps,sampled):f.write(f"{slots.index(p['id'])} {p['id']} {v.min()} {v.max()}\n")
   np.savetxt(f,sampled.T,fmt='%.9g')
  held_ev=d/(m+'-held.evt')
  with held_ev.open('w') as f:
   for j,v in enumerate(sampled.T):
    for p,value in zip(ps,v):f.write(f"{j*64} {p['id']} {float(value)!r}\n")
  osc=d/(m+'.osc');ref=d/(m+'-sc.wav');run(['sclang','-D','-l',sclang_config,'--',repo/'experiments/qt-faust/portable/render_direct_reference.scd',d/'timoxDirect.scsyndef',osc,N,rate,*initial,plan],d/(m+'.sclang.log'))
  log=run(['scsynth','-N',osc,wav,ref,rate,'WAV','float','-i',2,'-o',2,'-z',64,'-w',1024,'-m',131072,'-U',os.environ['SCMIXER_SC_PLUGIN_DIR']],d/(m+'.scsynth.log'));assert not any(x in log for x in ('FAILURE','ERROR','exceeded'))
  sr,a=wavfile.read(ref);assert sr==rate and a.shape[0]>=N and a.shape[1:]==(2,) and np.isfinite(a).all();a=a[:N];held=render(d/'base',d/'main.f32',held_ev,d/(m+'-oracle.f32'),1)
  row=dict(effect=e,mode=m,threshold=.0003,sourceSha=sha(d/'base.dsp'),synthdefSha=sha(d/'timoxDirect.scsyndef'),inputSha=sha(d/'main.f32'),originalModSha=sha(rawfile),sampledScheduleSha=sha(plan),referenceSha=sha(ref),raw=score('waveform',a,raw),heldOriginal=score('waveform',a,held),candidates={})
  for n in ['norm','no-norm']+(['pluck'] if e=='scvst.acid13' else []):
   exe=d/(m+'-'+n);o=d/(m+'-'+n+'.f32');p=d/(m+'-'+n+'-part.f32');x=render(exe,main,ev,o,0);y=render(exe,main,ev,p,1);assert np.isfinite(x).all() and np.isfinite(y).all();row['candidates'][n]=dict(scScore=score('waveform',a,x),heldOracleMax=float(np.max(np.abs(x.astype('float64')-held.astype('float64')))),partitionMax=float(np.max(np.abs(x.astype('float64')-y.astype('float64')))),outputSha=sha(o),partitionSha=sha(p),peak=float(np.max(np.abs(x))))
  rows.append(row);print(json.dumps(row),flush=True);(w/'results.json').write_text(json.dumps(rows,indent=2))
assert len(rows)==4
# Keep the qualification red if any chosen candidate remains outside the existing threshold.
for row in rows:
 chosen=row['candidates']['pluck' if row['effect']=='scvst.acid13' else 'norm'];print(row['effect'],row['mode'],chosen['scScore'],chosen['partitionMax'],flush=True)
assert all(row['candidates']['pluck' if row['effect']=='scvst.acid13' else 'norm']['scScore']<=row['threshold'] and row['candidates']['pluck' if row['effect']=='scvst.acid13' else 'norm']['partitionMax']==0 for row in rows),'At least one candidate still exceeds the historical SC threshold'
