"""Compile the Morsure circuit actually authored through Swagger, and compare the historical DSP."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile

from portable_defs import ROOT, HERE, generate_dsps


def main(faust, lib, include, fc, compiler="g++"):
    catalog = json.loads((ROOT / "engine/src/contract/faust-dsp.json").read_text(encoding="utf-8"))
    original = next(e for e in catalog["effects"] if e["id"] == "scvst.acid01")
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        out = root / "out"
        out.mkdir()
        defs = json.loads(subprocess.check_output(
            ["node", str(ROOT / "engine/tests/helpers/morsure-plan.mjs")],
            cwd=ROOT, timeout=120))
        rebuilt, = [d for d in defs if d.get("faust", {}).get("composition")]
        reference = {"name": original["id"], "width": original["descriptor"]["inputs"],
                     "faust": {"id": original["id"], "sourceSha256": original["descriptor"]["sourceSha256"]}}
        # Use the production compiler for both native definitions, including its
        # exact library preparation, options and compiled descriptor checks.
        # Neither native definition requires a sclang process.
        generate_dsps([reference, rebuilt], root / "work", out, "not-a-sclang",
                      faust, lib, Path(fc).resolve())
        exe = out / "check.exe"
        subprocess.run([compiler, "-std=c++17", "-O2", "-I", out, "-I", include,
                        HERE / "test_morsure.cpp", "-o", exe], check=True, timeout=120)
        subprocess.run([exe], check=True, timeout=30)


if __name__ == "__main__":
    main(*sys.argv[1:])
