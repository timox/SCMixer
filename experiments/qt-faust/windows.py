"""Reproduce the Windows-only experiment from the repository root."""
import hashlib
from statistics import median
import numpy as np
from reference import render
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
if sys.argv[1:] == ["--generate"]:
    # The portable build (portable/build.py) generates its own SynthDefs from the exported graph.
    import json
    Path("tools.json").write_text(json.dumps(dict(sclang=str(sclang), faust=str(compiler), include=str(include),
                                                  lib=str(lib))), encoding="utf-8")
    Path("include.txt").write_text(str(include), encoding="utf-8")
    sys.exit(0)
run(sys.executable, src / "prepare.py")
run(sclang, "-D", (work / "build/pair.scd").as_posix(), cwd=sclang.parent)
run(sys.executable, "-m", "translator.build", "--project", work, "--no-sclang", cwd=root / "fc")
gen = work / "build/faust"
for effect in ["deckEq", "deckVcf", "busEq"]:
    run(compiler, "-I", lib, "-lang", "cpp", "-single", "-cn", effect, effect + ".dsp",
        "-o", effect + ".hpp", cwd=gen)


i = np.arange(8)
phase = np.arange(1024)[:, None] * (2 * np.pi / 1024)
signal = (0.03 * np.sin((5*i+2)*phase + 0.05*i) + 0.00231 * np.sin((11*i+57)*phase + 0.42)
          + 0.007 * np.cos((43*i+113)*phase)).astype("<f4")
signal.tofile("input.f32")
render(root, src, sclang, signal)
for target, cpu in [("local", "-march=native"), ("fma", "-mfma"), ("standard", "-march=x86-64")]:
    run("g++", "-std=c++17", "-O3", "-ffp-contract=off", cpu, "-I", gen, "-I", include,
        src / "windows.cpp", "-o", target + ".exe")
    for mode in ("flat", "vcf"):
        measurements = {"bus": [], "direct": []}
        baseline = None
        for route in ["bus", "direct", "direct", "bus", "bus", "direct"]:
            path = Path(f"{target}-{mode}-{route}.raw")
            seconds = float(subprocess.check_output([work / (target+".exe"), route, mode, path], timeout=120))
            values = np.fromfile(path, dtype="<f4").reshape(196608, 4)
            if not np.isfinite(values).all() or not np.any(values, axis=0).all():
                sys.exit("Invalid or silent channel")
            pair = path.read_bytes(), Path("meters.bin").read_bytes()
            if baseline is not None and pair != baseline:
                sys.exit(f"Non-identical output or probes for {target} {mode} {route}")
            baseline = pair
            measurements[route].append(seconds)
        reference = np.fromfile(f"sc-{mode}-direct.raw", dtype="<f4").reshape(-1,4)[196608:393216]
        if target != "local":
            other = np.fromfile(f"local-{mode}-direct.raw", dtype="<f4").reshape(-1,4)
            print("COMPILER_DELTA", target, mode, np.abs(values-other).max(axis=0), flush=True)
        print("MAX_DELTA", target, mode, np.abs(values-reference).max(axis=0), flush=True)
        print("WINDOWS", target, mode, measurements,
              "cpu seconds per 8.192s", {r: median(t) for r, t in measurements.items()}, flush=True)
