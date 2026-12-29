# Reuse the exact input / renderer and score helpers used for the focused new off-grid case.
from pathlib import Path
exec(Path("qualify.py").read_text().split("results=[]",1)[0]) if "Path" in globals() else None
results=[]
for e in json.loads(Path("rest.json").read_text())["effects"]:
    work=Path(e["id"])
    specs={p["id"]:p for p in e["descriptor"]["parameters"]}
    usr=[p for p in specs.values() if p.get("role")!="transport"]
    for rate in [44100,48000,96000]:
        out=work/str(rate);out.mkdir(exist_ok=True)
        t=np.arange(N)/rate
        stereo=np.asarray([.25*np.sin(2*np.pi*83*t)+.06*np.cos(2*np.pi*331*t),.15*np.cos(2*np.pi*127*t)-.05*np.sin(2*np.pi*271*t)],dtype=np.float32)
        ip=out/"input.f32";stereo.tofile(ip)
        ev=[(0,k,p["default"]) for k,p in specs.items()]
        for j,p in enumerate(usr):
            for i,(b,o) in enumerate([(180,17),(181,47),(240,63),(241,1),(390,0),(390,17),(390,47),(535,31),(620,63),(690,7),(780,47),(940,17),(1120,13),(1300,63)]):
                v=np.clip(p["default"]+(p["max"]-p["min"])*[.08,-.08,.16,-.16][(i+j)%4],p["min"],p["max"])
                ev.append((b*64+o,p["id"],v))
        if "hostPhase" in specs:
            ev.extend([(0,"hostBpm",140),(0,"hostPositioned",1)])
            ev.extend([(b*64,"hostPhase",(b*64/rate*140/240)%1) for b in range(N//64)])
        b={k:series(ev,k,p["default"]) for k,p in specs.items()}
        aligned=[(i,k,float(a[i])) for k,a in b.items() for i in range(0,N,64) if i==0 or a[i]!=a[i-64]]
        oracle,oh=actual(out,"original",rate,aligned,ip,0,strict="strict")
        old,oldh=actual(out,"original",rate,ev,ip,1,strict="strict")
        cand,ch=actual(out,"candidate",rate,ev,ip,0,strict="strict")
        candpart,ph=actual(out,"candidate",rate,ev,ip,1,strict="strict")
        row={"id":e["id"],"rate":rate,"channels":2,"controls":len(usr),"oldVsAligned":maxdiff(old,oracle),"candidateVsAligned":maxdiff(cand,oracle),"partition":maxdiff(cand,candpart),"oldWaveform":score("waveform",oracle,old),"candidateWaveform":score("waveform",oracle,cand),"sha":[oh,oldh,ch,ph],"inputSha256":sha(ip)}
        print(json.dumps(row),flush=True);results.append(row)
        Path("rest-results.json").write_text(json.dumps(results,indent=2))
