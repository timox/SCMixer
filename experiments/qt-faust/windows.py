"""Reproduce the Windows-only experiment from the repository root."""
import hashlib
import os
from pathlib import Path
import subprocess
import sys
import urllib.request

src = Path(__file__).resolve().parent
root = Path.cwd()
if sys.platform != "win32":
    sys.exit("Windows x64 required")


def run(*cmd, **kwargs):
    print(*cmd, flush=True)
    subprocess.run(cmd, check=True, timeout=180, **kwargs)


def extract(repo, version, name, digest):
    url = f"https://github.com/{repo}/releases/download/{version}/{name}"
    urllib.request.urlretrieve(url, name)
    with open(name, "rb") as f:
        if hashlib.file_digest(f, "sha256").hexdigest() != digest:
            sys.exit(f"Invalid digest: {name}")
    run("7z", "x", name, "-o" + name + ".dir", "-y", "-bso0")
    return Path(name + ".dir").resolve()


work = root / "win-bench"
work.mkdir()
os.chdir(work)
sc = extract("supercollider/supercollider", "Version-3.14.1", "SuperCollider-3.14.1-win64.zip",
             "a5f95416307d35c039ca53a9f9c6151c26585064d3229521093a60dddb9458cd")
faust = extract("grame-cncm/faust", "2.95.5", "Faust-2.95.5-win64.exe",
                "2f834c09f59e0af4f541b23a9dc9b6525d0cfd9499989ee3b1754c5876134f7f")
sclang = next(sc.rglob("sclang.exe"))
compiler = next(faust.rglob("faust.exe"))
include = next(faust.rglob("faust/dsp/dsp.h")).parents[2]
lib = next(faust.rglob("stdfaust.lib")).parent
run(sys.executable, src / "prepare.py")
run(sclang, "-D", (work / "build/pair.scd").as_posix(), cwd=sclang.parent)
run(sys.executable, "-m", "translator.build", "--project", work, "--no-sclang", cwd=root / "fc")
gen = work / "build/faust"
for effect in ["deckEq", "deckVcf"]:
    run(compiler, "-I", lib, "-lang", "cpp", "-single", "-cn", effect, effect + ".dsp",
        "-o", effect + ".hpp", cwd=gen)
