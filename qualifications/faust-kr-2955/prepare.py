"""Qualification-only setup: pinned upstream files and the existing local proof."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

repo = Path(os.environ["SCMIXER_ROOT"]).resolve()
work = Path.cwd()
source = Path(os.environ["SCVST_ROOT"]).resolve()
fc = Path(os.environ["FC_ROOT"]).resolve()
portable = repo / "experiments/qt-faust/portable"
catalog = repo / "engine/src/contract/faust-dsp.json"

def run(*args, **kw):
    subprocess.run([str(x) for x in args], check=True, **kw)

def digest(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()

ids = {"scvst.direct." + n for n in ("coupe-bande", "filtre-et-niveau", "panoramique-mobile", "tremolo")}
effects = [e for e in json.loads(catalog.read_text())["effects"] if e["id"] in ids]
assert len(effects) == len(ids)
for n in ("bind_direct.py", "translate_portable.py", "render_direct_reference.scd"):
    (work / n).symlink_to(portable / n)
(work / "faust-dsp.js").symlink_to(catalog.with_suffix(".js"))
data = json.dumps({"effects": effects}, ensure_ascii=False)
(work / "catalog.json").write_text(data)
(work / "rest.json").write_text(data)
(work / "fc").symlink_to(fc, target_is_directory=True)
(work / "sclang.yaml").write_text("includePaths:\n  - " + os.environ.get("SCMIXER_SC_CLASSLIB", "/usr/share/SuperCollider/SCClassLibrary") + "\nexcludePaths: []\npostInlineWarnings: false\n")
for e in effects:
    d = work / e["id"]
    d.mkdir()
    original = source / e["provenance"]["path"]
    assert digest(original) == e["provenance"]["originalSha256"]
    shutil.copyfile(original, d / "effect.scd")
    run("sclang", "-D", "-l", work/"sclang.yaml", "--", work/"compile.scd", d, "16")
run(sys.executable, "-B", "generate.py", "original")
assert digest(fc/"translator/codegen.py") == "a99387ec924267f044919dde29def5a3811b79d3a52ed3052285526276570c24"
assert digest(fc/"translator/faust/sc.lib") == "dc08ed47aa98b89c47eb9a2fa0f326b86589e9411ce7daffa1eae951ae4ea892"
run("patch", "--batch", "--forward", "-p1", "-i", work/"control.patch", cwd=fc)
run(sys.executable, "-B", "generate.py", "candidate")
for name, patch in (("clockedkr-lib", "oscillator.patch"), ("clocked-filter-lib", "filter.patch")):
    d = work/name
    shutil.copytree(fc/"translator/faust", d)
    run("patch", "--batch", "--forward", "-p1", "-i", work/patch, cwd=d)
for n in ("speed.mjs", "filter-mod.mjs", "filter-oracles.mjs"):
    run("node", n)
expected = json.loads((work/"expected.json").read_text())
actual = {p:digest(p) for p in expected}
if actual != expected:
    raise RuntimeError("Source changed: " + ", ".join(p for p in actual if actual[p] != expected[p]))
(work/"source-results.json").write_text(json.dumps(actual, indent=2))
# Same sole change to the official benchmark rate as the previous proof; no DSP changes.
benchinc = work/"benchinc/faust/dsp"
benchinc.mkdir(parents=True)
h = (Path(os.environ["FAUST_INCLUDE"])/"faust/dsp/dsp-bench.h").read_text()
assert h.count("#define BENCH_SAMPLE_RATE 44100.0") == 1
(benchinc/"dsp-bench.h").write_text(h.replace("#define BENCH_SAMPLE_RATE 44100.0", "#define BENCH_SAMPLE_RATE 48000.0"))
print("Sources identiques à la qualification #347 :", len(actual), flush=True)
