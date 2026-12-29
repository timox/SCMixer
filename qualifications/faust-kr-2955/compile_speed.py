import os,json,subprocess,concurrent.futures
from pathlib import Path
w=Path.cwd();inc=os.environ["FAUST_INCLUDE"];lib=os.environ["FAUST_LIB"]
base=w/"fc/translator/faust";mod=w/"clockedkr-lib"
def run(c,log):
 p=subprocess.run(c,capture_output=True,text=True,timeout=240)
 Path(log).write_text(p.stdout+p.stderr)
 if p.returncode:raise RuntimeError(f"{c}: {p.returncode} {p.stderr[-1000:]}")
def build(d):
 for n,source,L in [("candidate_kr","candidate",mod)]+[(v+"_"+kind+"_speed"+("_kr" if v=="candidate" and L==mod else ""),v+"_"+kind+"_speed",L) for kind in ("lfo","envelope") for v in ("original","candidate","oracle") for L in ([base,mod] if v=="candidate" else [base])]:
  run(["faust","-I",str(L),"-I",lib,"-lang","cpp","-single","-ftz","2","-cn",n,str(d/(source+".dsp")),"-o",str(d/(n+".hpp"))],d/(n+".compile.log"))
  run(["g++","-std=c++17","-O2","-ffp-contract=off","-I",str(d),"-I",inc,"-DCLASS="+n,'-DHEADER="'+n+'.hpp"',"render.cpp","-o",str(d/n)],d/(n+".cxx.log"))
 print("build",d.name,flush=True)
with concurrent.futures.ThreadPoolExecutor(max_workers=2) as ex:
 for f in concurrent.futures.as_completed([ex.submit(build,w/n) for n in ("scvst.direct.panoramique-mobile","scvst.direct.tremolo")]):f.result()
