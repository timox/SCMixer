import os,json,hashlib,subprocess
from pathlib import Path
import numpy as np
w=Path(__file__).resolve().parent
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
N=96000
def render(exe,rate,inp,events,out,part):
 subprocess.run([exe,str(rate),str(N),inp,events,out,str(part),'strict'],check=True,timeout=240)
def compare(a,b):return float(np.max(np.abs(a.astype(np.float64)-b.astype(np.float64))))
rows=[]
for d in sorted(w.glob('scvst.direct.*')):
 meta=json.load(open(d/'meta.json'));params=meta['descriptor']['parameters'];pcount=len(params)
 # The 19 original Direct sources are stereo; all other channels are sidechain only.
 for rate in (44100,48000,96000):
  dest=d/str(rate);dest.mkdir(exist_ok=True)
  i=np.arange(N);t=i/rate
  amp=np.where(i<8000,.1,np.where(i<32000,4.,np.where(i<64000,32.,4.)))
  inp=np.array([amp*(np.sin(2*np.pi*80*t)*.75+np.sin(2*np.pi*997*t)*.25),amp*(np.sin(2*np.pi*80*t+.3)*.65+np.sin(2*np.pi*1703*t)*.35)],dtype=np.float32)
  aux=np.where(i<123,0,np.where(i<72007,4*(.75+.25*np.sin(2*np.pi*113*t)),0)).astype(np.float32)
  (dest/'main.f32').write_bytes(inp.tobytes());(dest/'aux.f32').write_bytes(aux.tobytes());(dest/'withaux.f32').write_bytes(np.vstack([inp,aux]).tobytes())
  for mode in ('lfo','envelope'):
   fields=meta['plans'][mode]['fields']
   ev=dest/(mode+'.evt')
   events=[(0,p['id'],np.float32((p['min']+p['max'])/2)) for p in params]
   for at,sign in [(0,0),(123,1),(24013,-1),(48023,1),(72007,0),(85003,-1)]:
    events.extend((at,f['id'],np.float32(sign*f['max'])) for f in fields)
   ev.write_text(''.join(f'{at} {label} {float(v)!r}\n' for at,label,v in sorted(events,key=lambda e:e[0])))
   mainInput=dest/('withaux.f32' if mode=='envelope' else 'main.f32')
   oracleInput=dest/'aux.f32'
   out=dest/(mode+'.f32');part=dest/(mode+'-part.f32');oracle=dest/(mode+'-params.f32');ref=dest/(mode+'-ref.f32')
   render(d/mode,rate,mainInput,ev,out,0);render(d/mode,rate,mainInput,ev,part,1)
   render(d/('oracle_'+mode),rate,oracleInput,ev,oracle,1)
   vals=np.fromfile(oracle,dtype=np.float32).reshape(pcount,N)
   assert np.isfinite(vals).all()
   baseev=dest/(mode+'-base.evt')
   with open(baseev,'w') as f:
    prev=None
    for at,v in enumerate(vals.T):
     changed=range(pcount) if prev is None else np.flatnonzero(v!=prev)
     for j in changed:f.write(f'{at} {params[j]["id"]} {float(v[j])!r}\n')
     prev=v.copy()
   base=d/'base'
   render(base,rate,dest/'main.f32',baseev,ref,1)
   a,b,c=[np.fromfile(p,dtype=np.float32) for p in [out,part,ref]]
   assert all(x.shape==(N*2,) for x in [a,b,c])
   finite=bool(np.isfinite(a).all() and np.isfinite(b).all() and np.isfinite(c).all())
   bounds=[]
   for p,v in zip(params,vals):
    lo=np.float32(p['min']);hi=np.float32(p['max']);bounds.append(dict(id=p['id'],min=float(v.min()),max=float(v.max()),atMin=int(np.count_nonzero(v==lo)),atMax=int(np.count_nonzero(v==hi)),inRange=bool(np.all(v>=lo) and np.all(v<=hi))))
   row=dict(id=d.name,rate=rate,mode=mode,frames=N,finite=finite,max=compare(a,c),partition=compare(a,b),identical=sha(out)==sha(ref),partitionIdentical=sha(out)==sha(part),peak=float(np.max(np.abs(a))),energy=float(np.sum(a.astype(np.float64)**2)),bounds=bounds,hashes={p.name:sha(p) for p in [mainInput,oracleInput,ev,out,part,oracle,ref,baseev]})
   rows.append(row)
   print(d.name,rate,mode,finite,row['max'],row['partition'],row['peak'],[ (b['id'],b['atMin'],b['atMax']) for b in bounds],flush=True)
   (w/'results.json').write_text(json.dumps(rows,indent=2))

assert len(rows)==114
passed=[x for x in rows if x['finite'] and x['max']<=1e-5 and x['partition']==0 and all(b['inRange'] and b['atMin']>0 and b['atMax']>0 for b in x['bounds'])]
print(f"{len(passed)}/{len(rows)} conformes au seuil oracle 1e-5; échecs:")
for x in rows:
 if x not in passed: print(x['id'],x['rate'],x['mode'],x['max'],x['partition'])
assert len(passed)==len(rows), "Divergences de modulation : voir results.json"
