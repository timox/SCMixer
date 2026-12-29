from pathlib import Path
exec(Path("qualify.py").read_text().split("results=[]",1)[0])
rows=[]
for e in json.loads(Path("rest.json").read_text())["effects"]:
 if e["id"] not in ("scvst.direct.filtre-et-niveau","scvst.direct.coupe-bande"):continue
 d=Path(e["id"]);specs={p["id"]:p for p in e["descriptor"]["parameters"]}
 for rate in (44100,48000,96000):
  q=d/f"filter-{rate}";q.mkdir(exist_ok=True)
  prior=d/str(rate);ip=prior/"input.f32";ip3=q/"auxinput.f32"
  t=np.arange(N)/rate;aux=np.where((np.arange(N)>=320*64)&(np.arange(N)<1000*64),.8*np.sin(2*np.pi*97*t),0).astype(np.float32)
  stereo=np.fromfile(ip,np.float32).reshape(2,N);np.vstack([stereo,aux]).tofile(ip3)
  ev=[];dep=[];zero=[]
  for j,(k,p) in enumerate(specs.items()):
   lo=float(p["min"]);span=float(p["max"])-lo;depth="modDepth_"+k;ev.append((0,k,lo+.35*span));zero.append((0,depth,0))
   ev += [(b*64+o,k,lo+span*x) for (b,o),x in zip([(180,17),(181,47),(240,63),(241,1),(390,0),(390,17),(390,47),(535,31),(620,63),(690,7),(780,47),(940,17),(1120,13),(1300,63)],[.4,.15,.6,.8,.25,.5,.75,.1,.9,.45,.2,.85,.3,.5] if j==0 else [.6,.85,.4,.2,.75,.5,.25,.9,.1,.55,.8,.15,.7,.5])]
   mul=1 if j==0 else -1
   dep.extend([(0,depth,0),(250*64+17,depth,mul*.08*span),(500*64+47,depth,-mul*.08*span),(850*64+63,depth,0),(1100*64+1,depth,mul*.04*span),(1350*64+29,depth,0)])
  neutral,zh=actual(q,"candidate_filter",rate,ev,ip,0,strict="strict")
  for kind in ("lfo","envelope"):
   on=ip3 if kind=="envelope" else ip
   first,fh=actual(q,"candidate_"+kind+"_filter",rate,ev+dep,on,0,strict="strict")
   c,ch=actual(q,"clocked_"+kind+"_filter",rate,ev+dep,on,0,strict="strict")
   part,ph=actual(q,"clocked_"+kind+"_filter",rate,ev+dep,on,1,strict="strict")
   z,zzh=actual(q,"clocked_"+kind+"_filter",rate,ev+zero,on,0,strict="strict")
   row={"id":e["id"],"rate":rate,"mode":kind,"max":maxdiff(first,c),"partition":maxdiff(c,part),"neutral":maxdiff(neutral,z),"sha":[fh,ch,ph,zh,zzh],"inputSha256":sha(ip),"auxInputSha256":sha(ip3)}
   rows.append(row);print(row,flush=True)
  Path("filter-mod-results.json").write_text(json.dumps(rows,indent=2))
