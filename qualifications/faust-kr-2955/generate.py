import sys,json,re,hashlib,os
from pathlib import Path
sys.path.insert(0,str(Path(os.environ.get("FC_SOURCE","fc")).resolve()))
from translator import codegen,scsyndef
from bind_direct import bind_direct
from translate_portable import portable_table
catalog=json.loads(Path(sys.argv[2] if len(sys.argv)>2 else "catalog.json").read_text())
for e in catalog["effects"]:
    work=Path(e["id"])
    s= (work/"effect.scd").read_bytes()
    assert hashlib.sha256(s).hexdigest()==e["provenance"]["originalSha256"]
    args=re.search(r"\{\s*\|input, (.*?)\|",s.decode()).group(1).split(", ")
    p={p["id"]:p for p in e["descriptor"]["parameters"]}
    specs={k:dict(min=float(p[k]["min"]),max=float(p[k]["max"]),default=float(p[k]["default"]),warp="lin") for k in args}
    for i in range(len(args),16):
        specs[f"unusedMacro{i+1}"]=dict(min=0,max=1,default=0,warp="lin")
    defn,metadata=bind_direct(scsyndef.load(work/"timoxDirect.scsyndef"),scsyndef,specs,with_transport=e["id"].startswith("scvst.acid"))
    t=codegen.translate(defn,metadata,portable_table())
    if sys.argv[1]=="original":
        assert t.code==e["source"], (work, t.code[:1000],e["source"][:1000])
    (work/(sys.argv[1]+".dsp")).write_text(t.code)
    print(e["id"],sys.argv[1],hashlib.sha256(t.code.encode()).hexdigest(),len(t.controls),t.tol)
