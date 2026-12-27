"""Actual mixed SC/native Faust compiler regression, using the atelier's exported graph."""
import copy
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile

from portable_defs import ROOT, generate_dsps, prepare_dsps


def main(tools_path, fc):
    tools = json.loads(Path(tools_path).read_text(encoding="utf-8"))
    fc = Path(fc).resolve()
    # Use the same model -> portable plan path as the atelier, no fixture DSP.
    js = """
import { hostModel } from './engine/src/session/host-model.js';
import { portableModel } from './engine/src/session/portable.js';
import { nativeFaustEffect } from './engine/src/contract/faust-dsp.js';
import scDsp from './engine/src/contract/sc-dsp.json' with {type:'json'};
const low = nativeFaustEffect('faust.lowend');
const volume = 'variant-' + scDsp.effects.find(e => e.id === 'scmixer.volume').uuid;
const effects = [{id: low.id, profile: 'Tight Kick'}, volume,
                 {id: low.id, profile: 'Deep Bass'}];
const {graph} = portableModel({content: hostModel(2, effects)});
console.log(JSON.stringify({graph, descriptor: low.descriptor}));
"""
    data = json.loads(subprocess.check_output(
        ["node", "--input-type=module", "-e", js], cwd=ROOT, text=True, timeout=60))
    graph, descriptor = data["graph"], data["descriptor"]
    defs, ops = graph["defs"], graph["lanes"][0]["ops"]
    assert len(defs) == 2 and ops[0]["def"] == ops[2]["def"] == 0
    assert ops[0]["args"] != ops[2]["args"] and defs[0]["faust"]["sourceSha256"] == descriptor["sourceSha256"]

    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        out = root / "out"
        out.mkdir()
        record = {"faust": []}
        work = root / "mixed"
        controls = generate_dsps(defs, work, out, tools["sclang"], tools["faust"], tools["lib"], fc,
                                 record=record)
        assert controls[0] == {p["id"]: p["default"] for p in descriptor["parameters"]}
        assert controls[1]["mxVar0"] == ops[1]["args"]["mxVar0"]
        assert len(record["faust"]) == 2
        assert record["faust"][0]["sourceSha256"] == descriptor["sourceSha256"]
        assert not (work / "build/synthdefs/d0.scsyndef").exists()
        assert (work / "build/synthdefs/d1.scsyndef").is_file()
        assert hashlib.sha256((work / "build/faust/d0.dsp").read_bytes()).hexdigest() == descriptor["sourceSha256"]

        # Build and exercise the real generated Faust factory (not a mock or a VST host).
        cpp = out / "check.cpp"
        settings = []
        for i in (0, 2):
            settings.append("\n".join(f'    *ui{i}.getParamZone("{key}") = {float(value)!r}f;'
                                     for key, value in ops[i]["args"].items()))
        cpp.write_text(f'''#include "Dsps.h"
#include <cmath>
#include <memory>
int main() {{
    std::unique_ptr<dsp> a(makeDef(0)), b(makeDef(0)), volume(makeDef(1));
    if (!a || !b || !volume) return 1;
    if (a->getNumInputs()!=2 || a->getNumOutputs()!=2 || volume->getNumInputs()!=2) return 2;
    a->init(48000); b->init(48000); volume->init(48000);
    MapUI ui0, ui2; a->buildUserInterface(&ui0); b->buildUserInterface(&ui2);
    for (auto name = defControls[0]; **name; ++name)
        if (!ui0.getParamZone(*name) || !ui2.getParamZone(*name)) return 3;
{settings[0]}
{settings[1]}
    if (*ui0.getParamZone("punch") == *ui2.getParamZone("punch")) return 4;
    float left[64], right[64], a0[64], a1[64], b0[64], b1[64];
    float* input[] = {{left,right}}; float* outputA[] = {{a0,a1}}; float* outputB[] = {{b0,b1}};
    float difference = 0;
    for (int block=0; block<100; ++block) {{
        for (int i=0;i<64;i++) left[i]=right[i]=0.6f*std::sin((block*64+i)*0.012f);
        a->compute(64,input,outputA); b->compute(64,input,outputB);
        for (int i=0;i<64;i++) {{
            if (!std::isfinite(a0[i]) || !std::isfinite(a1[i]) || !std::isfinite(b0[i]) || !std::isfinite(b1[i])) return 5;
            difference += std::abs(a0[i]-b0[i]);
        }}
    }}
    return difference>0.01f ? 0 : 6;
}}
''', encoding="utf-8")
        exe = out / "check.exe"
        subprocess.run(["g++", "-std=c++17", "-O2", "-I", tools["include"], cpp, "-o", exe],
                       check=True, timeout=120)
        subprocess.run([exe], check=True, timeout=30)

        # Pure native generation must not invoke either SC tool or FaustCollision.
        pure = root / "pure"
        pure_out = pure / "out"
        pure_out.mkdir(parents=True)
        assert generate_dsps(defs[:1], pure / "work", pure_out, "not-a-sclang", tools["faust"],
                             tools["lib"], root / "no-translator") == controls[:1]

        for tag, change in (
                ("hash", {"faust": {**defs[0]["faust"], "sourceSha256": "0"*64}}),
                ("width", {"width": 1}),
                ("variant", {"variant": {"formula": "input"}})):
            invalid = copy.deepcopy(defs[0]) | change
            try:
                prepare_dsps([invalid], root / tag, "not-a-sclang", fc)
            except subprocess.CalledProcessError:
                assert not list((root / tag).glob("build/synthdefs/*.dsp"))
            else:
                raise AssertionError(f"Native reference accepted: {tag}")
        try:
            prepare_dsps(defs[:1], root / "played", "not-a-sclang", fc, played=root / "sc")
        except subprocess.CalledProcessError:
            pass
        else:
            raise AssertionError("Native definition accepted by the legacy SC executor")
    print("Native Faust: mixed build, factory, independent profiles, pure native and four refusals passed")


if __name__ == "__main__":
    main(*sys.argv[1:])
