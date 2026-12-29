import os,sys,re,subprocess,hashlib,json
from pathlib import Path
import numpy as np
from scipy.io import wavfile
sys.path.insert(0,str(Path("fc").resolve()))
from tests.compare import score
root=Path.cwd()
N=96000
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
def run(cmd,log=None):
    p=subprocess.run([str(x) for x in cmd],capture_output=True,text=True,timeout=120)
    if log is not None:Path(log).write_text(p.stdout+p.stderr)
    if p.returncode:raise RuntimeError(f'{cmd} {p.returncode} {p.stdout[-800:]} {p.stderr[-800:]}')
    return p.stdout+p.stderr
def schedule(p,values):
    with open(p,"w") as f:
        for i,k,v in sorted(values,key=lambda x:x[0]):
            f.write(f"{i} {k} {np.float32(v):.9g}\n")
    return p
def series(events,k,default):
    a=np.full(N,default,dtype=np.float32)
    for i,key,v in sorted(events,key=lambda x:x[0]):
        if key==k:a[i:]=np.float32(v)
    return a
def actual(work,n,rate,events,ip,part=0,nout=2,strict="loose"):
    sched=schedule(work/(n+"-"+str(rate)+"-"+str(part)+"-"+str(len(events))+".evt"),events)
    out=sched.with_suffix(".f32")
    run([work.parent/n,rate,N,ip,sched,out,part,strict])
    a=np.fromfile(out,dtype=np.float32).reshape(nout,N).T
    assert np.isfinite(a).all()
    return a,sha(out)
def sc_ref(work,rate,base,fields,target,v,prefix,wav):
    slots=[p for p in fields]+["unused"]*(16-len(fields))+["hostBpm","hostPhase","hostPositioned"]
    plan=work/(prefix+".schedule")
    controls=[target]+(["hostBpm","hostPhase","hostPositioned"] if target=="drive" else [])
    seq=[v[::64]]+[base[k][::64] for k in controls[1:]]
    initial=[float(v[0]) if k==target else float(base[k][0]) if k in base else 0 for k in slots]
    specs={k:(float(seq[i].min()),float(seq[i].max())) for i,k in enumerate(controls)}
    with plan.open("w") as f:
        f.write(str(len(controls))+"\n")
        for k in controls:f.write(f"{slots.index(k)} {k} {specs[k][0]} {specs[k][1]}\n")
        np.savetxt(f,np.column_stack(seq),fmt="%.9g")
    osc=work/(prefix+".osc"); out=work/(prefix+".wav")
    run(["sclang","-D","-l",str(root/"sclang.yaml"),"--",root/"render_direct_reference.scd",work.parent/"timoxDirect.scsyndef",osc,N,rate,*initial,plan],work/(prefix+".sclang.log"))
    log=run(["scsynth","-N",osc,wav,out,rate,"WAV","float","-i",2,"-o",2,"-z",64,"-w",1024,"-m",131072,"-U",os.environ["SCMIXER_SC_PLUGIN_DIR"]],work/(prefix+".scsynth.log"))
    if any(w in log for w in ("FAILURE","ERROR","exceeded")):raise RuntimeError(log[-1000:])
    sr,a=wavfile.read(out)
    assert sr==rate and a.shape[0]>=N and a.shape[1:]==(2,) and np.isfinite(a).all()
    return a[:N],sha(out)
def maxdiff(a,b):return float(np.max(np.abs(a-b)))
