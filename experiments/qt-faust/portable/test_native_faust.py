"""Actual mixed SC/native Faust compiler regression, using the atelier's exported graph."""
import copy
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile

from portable_defs import ROOT, generate_dsps, prepare_dsps
from graph_data import build_tables, write_graph_data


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
    assert len(defs) == 2 and len(ops) == 3 and ops[0]["def"] == ops[2]["def"] == 0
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

        # The real host graph, without physical ports, enters the SAME executor.
        tables = write_graph_data(graph, controls, out)
        assert tables["inputCount"] == tables["outputs"] == descriptor["inputs"] == 2
        assert not tables["ports"] and not tables["sends"]
        wrong_width = copy.deepcopy(graph)
        wrong_width["host"]["output"]["width"] = 1
        physical = copy.deepcopy(graph)
        physical["lanes"][0]["inputs"] = [1, 2]
        for invalid in (wrong_width, physical):
            try:
                build_tables(invalid, controls)
            except ValueError:
                pass
            else:
                raise AssertionError("Invalid host bus accepted")

        # Compare actual graph output against the same compiled Faust classes in
        # their declared order; automation targets distinct instances, not copies.

        cpp = out / "check.cpp"
        settings = []
        for i, op in enumerate(ops):
            setting = {key: op["args"].get(key, value) for key, value in controls[op["def"]].items()}
            settings.append("\n".join(f'    *ui{i}.getParamZone("{key}") = {float(value)!r}f;'
                                       for key, value in setting.items()))
        cpp.write_text(f'''#include "Graph.h"
#include <cmath>
#include <cstdio>
#include <memory>
int main() {{
    static_assert(graph::inputCount==2 && graph::outputCount==2 && graph::portCount==0 && graph::sendCount==0);
    graph::Values shared;
    graph::Executor executor(shared);
    std::unique_ptr<dsp> a(makeDef(0)), volume(makeDef(1)), b(makeDef(0));
    if (!a || !b || !volume) return 1;
    if (a->getNumInputs()!=2 || a->getNumOutputs()!=2 || volume->getNumInputs()!=2) return 2;
    a->init(48000); b->init(48000); volume->init(48000);
    MapUI ui0, ui1, ui2;
    a->buildUserInterface(&ui0); volume->buildUserInterface(&ui1); b->buildUserInterface(&ui2);
    for (auto name = defControls[0]; **name; ++name)
        if (!ui0.getParamZone(*name) || !ui2.getParamZone(*name)) return 3;
{settings[0]}
{settings[1]}
{settings[2]}
    const int first = graph::Values::find(0, "punch"), second = graph::Values::find(2, "punch");
    if (first < 0 || second < 0 || first == second) return 4;
    const float warm = *ui0.getParamZone("punch"), deep = *ui2.getParamZone("punch");
    if (warm == deep) return 5;
    float input[2][64], stageA[2][64], stageB[2][64], reference[2][64], inplace[2][64], separate[2][64];
    float* src[] = {{input[0],input[1]}}, *middleA[] = {{stageA[0],stageA[1]}},
         *middleB[] = {{stageB[0],stageB[1]}}, *expected[] = {{reference[0],reference[1]}},
         *alias[] = {{inplace[0],inplace[1]}}, *output[] = {{separate[0],separate[1]}};
    double difference = 0, energy = 0;
    for (int block=0; block<100; ++block) {{
        if (block == 32) {{shared.at(first)=deep; *ui0.getParamZone("punch")=deep;}}
        if (block == 64) {{shared.at(second)=warm; *ui2.getParamZone("punch")=warm;}}
        for (int i=0;i<64;i++) {{
            input[0][i]=0.6f*std::sin((block*64+i)*0.012f);
            input[1][i]=0.4f*std::cos((block*64+i)*0.017f);
        }}
        a->compute(64,src,middleA); volume->compute(64,middleA,middleB); b->compute(64,middleB,expected);
        const bool same = block % 2;
        for (int c=0;c<2;++c) std::copy_n(input[c],64,inplace[c]);
        float** actual = same ? alias : output;
        executor.process(same ? alias : src, actual, 2, 64);
        for (int c=0;c<2;++c)
            for (int i=0;i<64;++i) {{
                if (!std::isfinite(actual[c][i]) || !std::isfinite(reference[c][i])) return 6;
                difference=std::max(difference,double(std::abs(actual[c][i]-reference[c][i])));
                energy+=double(actual[c][i])*actual[c][i];
            }}
    }}
    std::printf("Host graph maximum error %.9g, output energy %.9g\\n",difference,energy);
    return difference<=1e-5 && energy>0 ? 0 : 7;
}}
''', encoding="utf-8")
        exe = out / "check.exe"
        subprocess.run(["g++", "-std=c++17", "-O2", "-ffp-contract=off", "-I", ROOT / "experiments/qt-faust/portable",
                        "-I", out, "-I", tools["include"], cpp, "-o", exe], check=True, timeout=120)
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
    print("Native Faust: mixed build, host graph, independent automation, pure native and refusals passed")


if __name__ == "__main__":
    main(*sys.argv[1:])
