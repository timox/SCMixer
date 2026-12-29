from pathlib import Path
exec(Path("qualify.py").read_text().split("results=[]",1)[0])
import concurrent.futures
inc=os.environ["FAUST_INCLUDE"];lib=os.environ["FAUST_LIB"]
es=[e for e in json.loads(Path("rest.json").read_text())["effects"] if e["id"] in ("scvst.direct.filtre-et-niveau","scvst.direct.coupe-bande")]
def build(e):
 d=root/e["id"]
 for p in e["descriptor"]["parameters"]:
  for kind in ("lfo","envelope"):
   n="oracle_"+kind+"_filter_"+p["id"];src=d/(n+".dsp")
   run(["faust","-I",lib,"-lang","cpp","-double","-ftz","2","-cn",n,src,"-o",d/(n+".hpp")],d/(n+".compile.log"))
   run(["g++","-std=c++17","-O2","-ffp-contract=off","-I",d,"-I",inc,"-DCLASS="+n,'-DHEADER="'+n+'.hpp"',"render.cpp","-o",d/n],d/(n+".cxx.log"))
 print("build",e["id"],flush=True)
with concurrent.futures.ThreadPoolExecutor(2) as ex:list(ex.map(build,es))
rows=[]
previous=json.loads(Path("filter-mod-results.json").read_text())
for e in es:
 d=Path(e["id"]);specs={p["id"]:p for p in e["descriptor"]["parameters"]}
 fields=re.search(r"\{\s*\|input, (.*?)\|",(d/"effect.scd").read_text()).group(1).split(", ")
 slots=fields+["unused"]*(16-len(fields))+["hostBpm","hostPhase","hostPositioned"]
 assert set(fields)==set(specs)
 for rate in (44100,48000,96000):
  q=d/f"filter-{rate}";ip=d/str(rate)/"input.f32";ip3=q/"auxinput.f32";wav=q/"input.wav";apa=q/"aux.f32"
  np.fromfile(ip,np.float32).reshape(2,N).T
  wavfile.write(wav,rate,np.fromfile(ip,np.float32).reshape(2,N).T)
  np.fromfile(ip3,np.float32).reshape(3,N)[2].tofile(apa)
  for kind in ("lfo","envelope"):
   prior=next(x for x in previous if x["id"]==e["id"] and x["rate"]==rate and x["mode"]==kind)
   assert sha(ip)==prior["inputSha256"] and sha(ip3)==prior["auxInputSha256"]
   evf=q/f"clocked_{kind}_filter-{rate}-0-42.evt"
   out=evf.with_suffix(".f32");assert sha(out)==prior["sha"][1]
   ev=[(int(a),b,float(c)) for a,b,c in (l.split() for l in evf.read_text().splitlines())]
   vals={}
   hashes=[]
   for k in specs:
    oracle,oh=actual(q,"oracle_"+kind+"_filter_"+k,rate,[(a,b,c) for a,b,c in ev if b in (k,"modDepth_"+k)],apa if kind=="envelope" else ip,1,nout=1,strict="strict")
    vals[k]=oracle[::64,0];hashes.append(oh)
   init=[float(vals[k][0]) if k in vals else 0 for k in slots]
   plan=q/(kind+"-multi-ref.schedule")
   with plan.open("w") as f:
    f.write(str(len(fields))+"\n")
    for k in fields:f.write(f"{slots.index(k)} {k} {float(vals[k].min())} {float(vals[k].max())}\n")
    np.savetxt(f,np.column_stack([vals[k] for k in fields]),fmt="%.9g")
   osc=q/(kind+"-multi-ref.osc");refwav=q/(kind+"-multi-ref.wav")
   run(["sclang","-D","-l",str(root/"sclang.yaml"),"--",root/"render_direct_reference.scd",d/"timoxDirect.scsyndef",osc,N,rate,*init,plan],q/(kind+"-multi-ref.sclang.log"))
   log=run(["scsynth","-N",osc,wav,refwav,rate,"WAV","float","-i",2,"-o",2,"-z",64,"-w",1024,"-m",131072,"-U",os.environ["SCMIXER_SC_PLUGIN_DIR"]],q/(kind+"-multi-ref.scsynth.log"))
   if any(x in log for x in ("FAILURE","ERROR","exceeded")):raise RuntimeError(log[-1000:])
   sr,ref=wavfile.read(refwav);assert sr==rate and ref.shape[0]>=N and np.isfinite(ref).all()
   y=np.fromfile(out,np.float32).reshape(2,N).T
   row={"id":e["id"],"rate":rate,"mode":kind,"threshold":.004 if e["id"].endswith("coupe-bande") else .0005,"score":score("waveform",ref[:N],y),"max":maxdiff(ref[:N],y),"sha":[sha(refwav),sha(out),*hashes],"inputSha256":sha(ip),"scheduleSha256":sha(plan)}
   rows.append(row);print(row,flush=True)
  Path("filter-sc-results.json").write_text(json.dumps(rows,indent=2))
