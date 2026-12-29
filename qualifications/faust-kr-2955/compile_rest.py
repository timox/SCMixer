import os,json,subprocess,concurrent.futures
from pathlib import Path
root=Path.cwd()
include=os.environ["FAUST_INCLUDE"]
lib=os.environ["FAUST_LIB"]
def run(c,env,log):
    p=subprocess.run(c,env=env,capture_output=True,text=True,timeout=240)
    Path(log).write_text(p.stdout+p.stderr)
    if p.returncode:raise RuntimeError(f"{c}: {p.returncode} {p.stderr[-800:]}")
def work(e):
    d=root/e["id"];desc=e["descriptor"]
    for n in ("original","candidate"):
        env={**os.environ,**desc.get("compilerEnvironment",{})}
        run(["faust","-I",str(root/"fc/translator/faust"),"-I",lib,"-lang","cpp","-"+desc.get("precision","single"),*desc["compilerOptions"],"-cn",n,str(d/(n+".dsp")),"-o",str(d/(n+".hpp"))],env,d/(n+".compile.log"))
        run(["g++","-std=c++17","-O2","-ffp-contract=off","-I",str(d),"-I",include,"-DCLASS="+n,'-DHEADER="'+n+'.hpp"',"render.cpp","-o",str(d/n)],os.environ,d/(n+".cxx.log"))
    return e["id"]
es=json.loads(Path("rest.json").read_text())["effects"]
with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
    fs={pool.submit(work,e):e["id"] for e in es}
    for f in concurrent.futures.as_completed(fs):
        try:print(f.result(),"ok",flush=True)
        except Exception as x:print(fs[f],str(x),flush=True);raise
