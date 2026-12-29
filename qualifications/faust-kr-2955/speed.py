from pathlib import Path
exec(Path("qualify.py").read_text().split("results=[]",1)[0])
rows=[]
for e in json.loads(Path("rest.json").read_text())["effects"]:
 if e["id"] not in ("scvst.direct.panoramique-mobile","scvst.direct.tremolo"):continue
 d=Path(e["id"]);specs={p["id"]:p for p in e["descriptor"]["parameters"]};target="vitesseHz";other=next(k for k in specs if k!=target);p=specs[target]
 lo,hi=float(p["min"]),float(p["max"]);span=hi-lo;depth="modDepth_"+target
 for rate in (44100,48000,96000):
  prior=d/str(rate);q=d/f"speed-{rate}";q.mkdir(exist_ok=True)
  # Reuse prior base renders exactly, not requalify unchanged baseline.
  for ev in sorted(prior.glob("candidate-*.evt")):
   ip=prior/"input.f32";part=ev.stem.split("-")[2];output=q/(ev.stem+"_kr.f32")
   run([d/"candidate_kr",rate,N,ip,ev,output,part,"strict"])
   a=np.fromfile(ev.with_suffix(".f32"),np.float32);b=np.fromfile(output,np.float32);assert np.isfinite(b).all()
   row={"id":e["id"],"rate":rate,"event":ev.name,"mode":"prior base","max":maxdiff(a,b),"before":sha(ev.with_suffix(".f32")),"after":sha(output)}
   rows.append(row);print(row,flush=True)
  # New actual SC reference, active speed modulation with off-grid events.
  t=np.arange(N)/rate
  stereo=np.asarray([.25*np.sin(2*np.pi*83*t)+.06*np.cos(2*np.pi*331*t),.15*np.cos(2*np.pi*127*t)-.05*np.sin(2*np.pi*271*t)],dtype=np.float32)
  aux=np.where((np.arange(N)>=320*64)&(np.arange(N)<1000*64),.8*np.sin(2*np.pi*97*t),0).astype(np.float32)
  ip=q/"input.f32";ip3=q/"auxinput.f32";ipa=q/"aux.f32";wav=q/"input.wav";stereo.tofile(ip);np.vstack([stereo,aux]).tofile(ip3);aux.tofile(ipa);wavfile.write(wav,rate,stereo.T)
  ev=[(0,other,.65),(0,target,lo+.35*span)]
  ev +=[(b*64+o,target,lo+x*span) for (b,o),x in zip([(180,17),(181,47),(240,63),(241,1),(390,0),(390,17),(390,47),(535,31),(620,63),(690,7),(780,47),(940,17),(1120,13),(1300,63)],[.4,.15,.6,.8,.25,.5,.75,.1,.9,.45,.2,.85,.3,.5])]
  base={k:series(ev,k,v["default"]) for k,v in specs.items()};aligned=[(i,k,float(a[i])) for k,a in base.items() for i in range(0,N,64) if i==0 or a[i]!=a[i-64]]
  fields=re.search(r"\{\s*\|input, (.*?)\|",(d/"effect.scd").read_text()).group(1).split(", ")
  neutral,zh=actual(q,"candidate_kr",rate,ev,ip,0,strict="strict")
  for kind in ("lfo","envelope"):
   n="candidate_"+kind+"_speed";on=ip3 if kind=="envelope" else ip
   plan=ev+[(0,depth,0),(250*64+17,depth,.08*span),(500*64+47,depth,-.08*span),(850*64+63,depth,0),(1100*64+1,depth,.04*span),(1350*64+29,depth,0)]
   ora,oh=actual(q,"oracle_"+kind+"_speed",rate,[(i,k,v) for i,k,v in plan if k in (target,depth)],ipa if kind=="envelope" else ip,1,nout=1,strict="strict")
   ref,rh=sc_ref(q,rate,base,fields,target,ora[:,0],kind+"-speed-ref",wav)
   a,ah=actual(q,"original_"+kind+"_speed",rate,plan,on,0,strict="strict")
   b,bh=actual(q,n,rate,plan,on,0,strict="strict")
   c,ch=actual(q,n+"_kr",rate,plan,on,0,strict="strict")
   cp,ph=actual(q,n+"_kr",rate,plan,on,1,strict="strict")
   op=[x for x in aligned if x[1]!=target]+[(i,target,float(ora[i,0])) for i in range(0,N,64)]
   o,oh2=actual(q,"original",rate,op,ip,int(kind=="envelope"),strict="strict")
   z=ev+[(0,depth,0)]
   cz,czh=actual(q,n+"_kr",rate,z,on,0,strict="strict")
   row={"id":e["id"],"rate":rate,"mode":kind,"threshold":1e-6,"old":score("waveform",ref,a),"first":score("waveform",ref,b),"kr":score("waveform",ref,c),"maxVsFirst":maxdiff(b,c),"maxVsOracle":maxdiff(o,c),"partition":maxdiff(c,cp),"neutral":maxdiff(neutral,cz),"sha":[rh,ah,bh,ch,ph,oh,oh2,zh,czh],"inputSha256":sha(ip)}
   rows.append(row);print(row,flush=True)
  Path("speed-results.json").write_text(json.dumps(rows,indent=2))
