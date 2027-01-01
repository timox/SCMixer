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
        defs = json.loads(subprocess.check_output(
            ["node", "--input-type=module", "-e", """
import {composeFaust} from './engine/src/contract/faust-composition.js';
import {readFileSync} from 'node:fs';
import {parse} from './engine/node_modules/yaml/dist/index.js';
const spec = parse(readFileSync('engine/openapi.yaml','utf8'));
const d = composeFaust(spec.paths['/api/components/compositions'].post.requestBody.content['application/json'].examples.microSilences.value);
console.log(JSON.stringify([{name: d.id, width: d.descriptor.inputs, faust: {id: d.id, sourceSha256: d.descriptor.sourceSha256, composition: d.composition}}]));
"""], cwd=ROOT, timeout=30))
        # Exercise the existing portable translator on the same definition snapshot
        # that the HTTP circuit exports. It reconstructs the trusted Faust source.
        (out / "defs.json").write_text(json.dumps(defs), encoding="utf-8")
        subprocess.run(["node", str(ROOT / "engine/tools/portable-sc.mjs"),
                        str(out / "defs.json"), str(out / "portable.scd"), str(out)],
                       cwd=ROOT, check=True, timeout=30)
        descriptor = json.loads((out / "d0.native.json").read_text(encoding="utf-8"))
        (out / "effect.dsp").write_bytes((out / "d0.native.dsp").read_bytes())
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
