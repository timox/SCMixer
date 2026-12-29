import os,json,subprocess
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
import numpy as np
from hashlib import sha256
w=Path.cwd()
inc=os.environ["FAUST_INCLUDE"];lib=os.environ["FAUST_LIB"]
def run(c,log=None):
 p=subprocess.run(list(map(str,c)),capture_output=True,text=True,timeout=240)
 if log:Path(log).write_text(p.stdout+p.stderr)
 if p.returncode:raise RuntimeError(f"{c}: {p.returncode} {p.stderr[-1000:]}")
def sha(p):return sha256(Path(p).read_bytes()).hexdigest()
def build(e):
 d=w/e;n="candidate_filter";source="candidate"
 run(["faust","-I",w/"clocked-filter-lib","-I",lib,"-lang","cpp","-double","-ftz","2","-cn",n,d/(source+".dsp"),"-o",d/(n+".hpp")],d/(n+".compile.log"))
 run(["g++","-std=c++17","-O2","-ffp-contract=off","-I",d,"-I",inc,"-DCLASS="+n,'-DHEADER="'+n+'.hpp"',"render.cpp","-o",d/n],d/(n+".cxx.log"))
 rows=[]
 for rate in (44100,48000,96000):
  prior=d/str(rate);q=d/f"filter-{rate}";q.mkdir(exist_ok=True)
  for ev in sorted(prior.glob("candidate-*.evt")):
   ip=prior/"input.f32";part=ev.stem.split("-")[2];output=q/(ev.stem+"_filter.f32")
   run([d/n,rate,96000,ip,ev,output,part,"strict"])
   a=np.fromfile(ev.with_suffix(".f32"),np.float32);b=np.fromfile(output,np.float32);assert np.isfinite(b).all()
   row={"id":e,"rate":rate,"event":ev.name,"max":float(np.max(np.abs(a-b))),"before":sha(ev.with_suffix(".f32")),"after":sha(output)}
   rows.append(row);print(row,flush=True)
 return rows
with ThreadPoolExecutor(2) as ex:rows=[r for group in ex.map(build,("scvst.direct.filtre-et-niveau","scvst.direct.coupe-bande")) for r in group]
Path("filter-base-results.json").write_text(json.dumps(rows,indent=2))
