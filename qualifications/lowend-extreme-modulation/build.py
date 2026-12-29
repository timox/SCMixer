import os,json,hashlib,subprocess,concurrent.futures
from pathlib import Path
w=Path(__file__).resolve().parent
r=w
inc=Path(os.environ["FAUST_INCLUDE"])
lib=Path(os.environ["FAUST_LIB"])
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
def build(p):
 name=p.stem
 h=p.with_suffix('.hpp'); exe=p.with_suffix('')
 args=['faust','-I',str(lib),'-lang','cpp','-single','-ftz','2','-cn','D',str(p),'-o',str(h)]
 s=subprocess.run(args,check=True,capture_output=True,text=True,timeout=240)
 p.with_suffix('.compile.log').write_text(s.stdout+s.stderr)
 args2=['g++','-std=c++17','-O2','-ffp-contract=off','-I',str(p.parent),'-I',str(inc),'-DCLASS=D','-DHEADER="'+h.name+'"',str(r/'render.cpp'),'-o',str(exe)]
 s=subprocess.run(args2,check=True,capture_output=True,text=True,timeout=240)
 p.with_suffix('.cxx.log').write_text(s.stdout+s.stderr)
 row=dict(source=str(p.relative_to(w)),sourceSha=sha(p),headerSha=sha(h),executableSha=sha(exe),faust=args,cxx=args2)
 print(row["source"],row["headerSha"],flush=True);return row
with concurrent.futures.ThreadPoolExecutor(max_workers=2) as ex:
 rows=list(ex.map(build,sorted(w.glob('faust.*/*.dsp'))))
(w/'build-results.json').write_text(json.dumps(rows,indent=2))
