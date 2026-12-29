import os,subprocess
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
w=Path.cwd()
inc=os.environ["FAUST_INCLUDE"];lib=os.environ["FAUST_LIB"]
def run(c,log):
 p=subprocess.run(list(map(str,c)),capture_output=True,text=True,timeout=240)
 Path(log).write_text(p.stdout+p.stderr)
 if p.returncode:raise RuntimeError(f"{c}: {p.returncode} {p.stderr[-1000:]}")
def build(e):
 d=w/e
 for kind in ("lfo","envelope"):
  for v in ("original","candidate","clocked"):
   n=v+"_"+kind+"_filter";source=("candidate" if v=="clocked" else v)+"_"+kind+"_filter"
   L=w/("clocked-filter-lib" if v=="clocked" else "fc/translator/faust")
   run(["faust","-I",L,"-I",lib,"-lang","cpp","-double","-ftz","2","-cn",n,d/(source+".dsp"),"-o",d/(n+".hpp")],d/(n+".compile.log"))
   run(["g++","-std=c++17","-O2","-ffp-contract=off","-I",d,"-I",inc,"-DCLASS="+n,'-DHEADER="'+n+'.hpp"',"render.cpp","-o",d/n],d/(n+".cxx.log"))
 print("build",e,flush=True)
with ThreadPoolExecutor(2) as ex:list(ex.map(build,("scvst.direct.filtre-et-niveau","scvst.direct.coupe-bande")))
