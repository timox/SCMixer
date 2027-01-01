"""Compile the Morsure circuit actually authored through Swagger, and compare the historical DSP."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile

from faust_ui import verify_faust_ui
from portable_defs import ROOT, HERE


def main(faust, lib, include, compiler="g++"):
    catalog = json.loads((ROOT / "engine/src/contract/faust-dsp.json").read_text(encoding="utf-8"))
    original = next(e for e in catalog["effects"] if e["id"] == "scvst.acid01")
    with tempfile.TemporaryDirectory() as directory:
        out = Path(directory)
        defs = json.loads(subprocess.check_output(
            ["node", str(ROOT / "engine/tests/helpers/morsure-plan.mjs")],
            cwd=ROOT, timeout=120))
        index, = [i for i, d in enumerate(defs) if d.get("faust", {}).get("composition")]
        (out / "defs.json").write_text(json.dumps(defs), encoding="utf-8")
        subprocess.run(["node", str(ROOT / "engine/tools/portable-sc.mjs"),
                        str(out / "defs.json"), str(out / "portable.scd"), str(out)],
                       cwd=ROOT, check=True, timeout=30)
        descriptor = json.loads((out / f"d{index}.native.json").read_text(encoding="utf-8"))
        (out / "rebuilt.dsp").write_bytes((out / f"d{index}.native.dsp").read_bytes())
        (out / "original.dsp").write_text(original["source"], encoding="utf-8")
        for stem, class_name, d in (
                ("original", "OriginalMorsure", original["descriptor"]),
                ("rebuilt", "RebuiltMorsure", descriptor)):
            subprocess.run([faust, "-I", lib, *d["compilerOptions"], "-json", "-lang", "cpp",
                            "-cn", class_name, stem + ".dsp", "-o", stem + ".hpp"],
                           cwd=out, check=True, timeout=120)
            info = json.loads((out / (stem + ".dsp.json")).read_text(encoding="utf-8"))
            verify_faust_ui(info, d["inputs"], d["outputs"], {p["id"]: p for p in d["parameters"]})
        exe = out / "check.exe"
        subprocess.run([compiler, "-std=c++17", "-O2", "-I", out, "-I", include,
                        HERE / "test_morsure.cpp", "-o", exe], check=True, timeout=120)
        subprocess.run([exe], check=True, timeout=30)


if __name__ == "__main__":
    main(*sys.argv[1:])
