"""Compile the actual reusable Faust composition and measure its sample timing."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile

from faust_ui import verify_faust_ui
from portable_defs import ROOT, HERE


def main(faust, lib, include, compiler="g++"):
    with tempfile.TemporaryDirectory() as directory:
        out = Path(directory)
        effect = json.loads(subprocess.check_output(
            ["node", "--input-type=module", "-e", """
import {nativeFaustEffect} from './engine/src/contract/faust-dsp.js';
console.log(JSON.stringify(nativeFaustEffect('faust.micro-silences.3')));
"""], cwd=ROOT, timeout=30))
        descriptor = effect["descriptor"]
        (out / "effect.dsp").write_text(effect["source"], encoding="utf-8")
        subprocess.run([faust, "-I", lib, *descriptor["compilerOptions"], "-json", "-lang", "cpp",
                        "-cn", "MicroSilences", "effect.dsp", "-o", "effect.hpp"],
                       cwd=out, check=True, timeout=60)
        info = json.loads((out / "effect.dsp.json").read_text(encoding="utf-8"))
        verify_faust_ui(info, descriptor["inputs"], descriptor["outputs"],
                        {p["id"]: p for p in descriptor["parameters"]})
        exe = out / "check.exe"
        subprocess.run([compiler, "-std=c++17", "-O2", "-I", out, "-I", include,
                        HERE / "test_micro_silences.cpp", "-o", exe], check=True, timeout=120)
        subprocess.run([exe], check=True, timeout=10)


if __name__ == "__main__":
    main(*sys.argv[1:])
