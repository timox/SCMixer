# Diagnostic only: replay the same -double source with double-valued control oracle.
# Published artifact / product ABI remains Float32.
import json,hashlib,subprocess
from pathlib import Path
import numpy as np
w=Path(__file__).resolve().parent;N=96000
previous={(r['id'],r['rate'],r['mode']):r for r in json.load(open(w/'previous.json'))}
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
def ash(a):return hashlib.sha256(np.ascontiguousarray(a).tobytes()).hexdigest()
def render(exe,rate,inp,events,out,part,channels):
 subprocess.run([exe,str(rate),str(N),inp,events,out,str(part),'strict'],check=True,timeout=240)
 a=np.fromfile(out,np.float64);assert a.shape==(channels*N,) and np.isfinite(a).all(); return a
rows=[]
for d in sorted(w.glob('scvst.direct.*')):
 meta=json.load(open(d/'meta.json'));params=meta['descriptor']['parameters'];pcount=len(params);assert meta['descriptor']['precision']=='double'
 for rate in (44100,48000,96000):
  dest=d/str(rate);dest.mkdir(exist_ok=True);i=np.arange(N);t=i/rate; amp=np.where(i<8000,.1,np.where(i<32000,4.,np.where(i<64000,32.,4.)))
  inp=np.array([amp*(np.sin(2*np.pi*80*t)*.75+np.sin(2*np.pi*997*t)*.25),amp*(np.sin(2*np.pi*80*t+.3)*.65+np.sin(2*np.pi*1703*t)*.35)],dtype=np.float32); aux=np.where(i<123,0,np.where(i<72007,4*(.75+.25*np.sin(2*np.pi*113*t)),0)).astype(np.float32)
  for n,a in [('main',inp),('aux',aux),('withaux',np.vstack([inp,aux]))]:
   (dest/(n+'.f64')).write_bytes(a.astype(np.float64).tobytes());(dest/(n+'.f32')).write_bytes(a.tobytes())
  for mode in ('lfo','envelope'):
   old=previous[(d.name,rate,mode)]; fields=meta['plans'][mode]['fields']; ev=dest/(mode+'.evt'); events=[(0,p['id'],np.float32((p['min']+p['max'])/2)) for p in params]
   for at,sign in [(0,0),(123,1),(24013,-1),(48023,1),(72007,0),(85003,-1)]: events.extend((at,f['id'],np.float32(sign*f['max'])) for f in fields)
   ev.write_text(''.join(f'{at} {label} {float(v)!r}\n' for at,label,v in sorted(events,key=lambda e:e[0]))); name='withaux' if mode=='envelope' else 'main'; main=dest/(name+'.f64'); oracleIn=dest/'aux.f64';
   assert all(sha(dest/k)==old['hashes'][k] for k in (name+'.f32','aux.f32',ev.name)),(d.name,rate,mode)
   a=render(d/mode,rate,main,ev,dest/(mode+'.f64'),0,2);b=render(d/mode,rate,main,ev,dest/(mode+'-part.f64'),1,2)
   oracle=render(d/('oracle_'+mode),rate,oracleIn,ev,dest/(mode+'-params.f64'),1,pcount).reshape(pcount,N)
   oldOutputMatch=ash(a.astype(np.float32))==old['hashes'][mode+'.f32'];oldPartMatch=ash(b.astype(np.float32))==old['hashes'][mode+'-part.f32'];oldOracleMatch=ash(oracle.astype(np.float32))==old['hashes'][mode+'-params.f32'];
   # The two parameter schedules differ ONLY by the Float32 rounding at the previous oracle boundary.
   refs={}
   for label,vals in [('exact',oracle),('rounded',oracle.astype(np.float32).astype(np.float64))]:
    p=dest/(mode+'-'+label+'.evt');
    with p.open('w') as f:
     prev=None
     for at,v in enumerate(vals.T):
      changed=range(pcount) if prev is None else np.flatnonzero(v!=prev)
      for j in changed:f.write(f'{at} {params[j]["id"]} {float(v[j])!r}\n')
      prev=v.copy()
    r=render(d/'base',rate,dest/'main.f64',p,dest/(mode+'-'+label+'-ref.f64'),1,2);refs[label]={'maxDouble':float(np.max(np.abs(a-r))),'maxFloat32':float(np.max(np.abs(a.astype(np.float32).astype(float)-r.astype(np.float32).astype(float)))),'refF32Sha':ash(r.astype(np.float32)),'refF64Sha':ash(r),'eventsSha':sha(p)}
   rec=dict(id=d.name,rate=rate,mode=mode,oldOutputMatch=oldOutputMatch,oldPartMatch=oldPartMatch,oldOracleMatch=oldOracleMatch,roundedEventsMatch=refs['rounded']['eventsSha']==old['hashes'][mode+'-base.evt'],roundedReferenceMatch=refs['rounded']['refF32Sha']==old['hashes'][mode+'-ref.f32'],partitionDoubleMax=float(np.max(np.abs(a-b))),oldMax=old['max'],parameterRoundMax=float(np.max(np.abs(oracle-oracle.astype(np.float32).astype(np.float64)))),references=refs)
   rows.append(rec);print(json.dumps(rec),flush=True);(w/'results.json').write_text(json.dumps(rows,indent=2))
assert len(rows)==12
# All prior identities must be reproduced before the counterfactual is credible.
assert all(x['oldOutputMatch'] and x['oldPartMatch'] and x['oldOracleMatch'] and x['roundedEventsMatch'] and x['roundedReferenceMatch'] and x['partitionDoubleMax']==0 and x['references']['exact']['maxDouble']==0 for x in rows),'At least one precision diagnostic is not exact'
