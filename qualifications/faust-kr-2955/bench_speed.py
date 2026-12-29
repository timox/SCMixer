import os,json,subprocess,concurrent.futures,statistics
from pathlib import Path
w=Path.cwd()
inc=os.environ["FAUST_INCLUDE"]
es=[e for e in json.loads(Path("rest.json").read_text())["effects"] if e["id"] in ("scvst.direct.panoramique-mobile","scvst.direct.tremolo")]
pri=json.loads(Path("prior-keys.json").read_text())
def build(e):
 d=w/e["id"]
 for n in ("candidate_kr",*[v+"_"+kind+"_speed"+s for kind in ("lfo","envelope") for v in ("original","candidate") for s in (("", "_kr") if v=="candidate" else ("",))]):
  out=d/(n+".bench")
  cmd=["g++","-std=c++17","-O3","-ffp-contract=off","-I",str(d),"-I",str(w/"benchinc"),"-I",inc,"-DCLASS="+n,'-DHEADER="'+n+'.hpp"',"bench.cpp","-o",str(out)]
  p=subprocess.run(cmd,capture_output=True,text=True,timeout=240)
  (d/(n+".bench.log")).write_text(p.stdout+p.stderr)
  if p.returncode:raise RuntimeError(f"{e['id']} {n}: {p.stderr[-1000:]}")
 return e["id"]
with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
 for f in concurrent.futures.as_completed([pool.submit(build,e) for e in es]):
  print("build",f.result(),flush=True)
rows=[]
for e in es:
 d=w/e["id"];specs={p["id"]:p for p in e["descriptor"]["parameters"]}
 p=specs["vitesseHz"];lo=float(p["min"]);span=float(p["max"])-lo
 for mode in ("base","lfo","envelope"):
  names=["original","candidate","candidate_kr"] if mode=="base" else ["original_"+mode+"_speed","candidate_"+mode+"_speed","candidate_"+mode+"_speed_kr"]
  keys=next(r["keys"] for r in pri if r["id"]==e["id"]) if mode=="base" else [f"{k}={.65 if k!='vitesseHz' else lo+.35*span}" for k in specs]+[f"modDepth_vitesseHz={.08*span}"]
  for mobile in range(2):
   data={n:[] for n in names}
   for k in range(3):
    for n in names[k:]+names[:k]:
     p=subprocess.run(["taskset","-c",str(min(os.sched_getaffinity(0))),str(d/(n+".bench")),str(mobile),*keys],text=True,capture_output=True,check=True)
     a=p.stdout.strip().split()
     data[n].append({"MBps":float(a[0]),"stddevTicks":float(a[1]),"bytes":int(a[2])})
   med=[statistics.median(x["MBps"] for x in data[k]) for k in names]
   row=dict(id=e["id"],mode=mode,random=bool(mobile),names=names,median=med,raw=data,keys=keys)
   rows.append(row);print(row["id"],mode,bool(mobile),med,flush=True)
   Path("speed-bench.json").write_text(json.dumps(rows,indent=2))
