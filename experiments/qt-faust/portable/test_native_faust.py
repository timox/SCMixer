"""Actual mixed SC/native Faust compiler regression, using the atelier's exported graph."""
import copy
import hashlib
import json
from pathlib import Path
import spectral_fft
import subprocess
import sys
import tempfile

from portable_defs import ROOT, generate_dsps, prepare_dsps, prepare_faust, compile_dsps
from graph_data import build_tables, write_graph_data
from sync_sc_vst import sha
from compile_options import faust_libraries, validate_model_compilation


def main(tools_path, fc, sc_vst):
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
#include <cstdlib>
#include <memory>
int main() {{
    static_assert(graph::inputCount==2 && graph::outputCount==2 && graph::portCount==0 && graph::sendCount==0);
    graph::Values shared;
    graph::Executor executor(shared, 48000);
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
    double difference = 0, energy = 0, peak = 0;
    auto change = [&](int op, MapUI& ui, const char* key, float value) {{
        const int index = graph::Values::find(op, key);
        if (index < 0 || !ui.getParamZone(key)) std::abort();
        shared.at(index)=value;
        *ui.getParamZone(key)=value;
    }};
    for (int block=0; block<100; ++block) {{
        if (block == 32) {{shared.at(first)=deep; *ui0.getParamZone("punch")=deep;}}
        if (block == 64) {{shared.at(second)=warm; *ui2.getParamZone("punch")=warm;}}
        // A floating host bus must preserve the expanded native gain, even past unity.
        if (block == 75) {{
            change(0, ui0, "punch", 36);
            change(0, ui0, "sustain", 36);
            change(0, ui0, "ratio", 1);
            change(2, ui2, "punch", 0);
            change(2, ui2, "sustain", 0);
            change(2, ui2, "ratio", 1);
        }}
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
                if (block >= 95) peak=std::max(peak,double(std::abs(actual[c][i])));
            }}
    }}
    std::printf("Host graph maximum error %.9g, output energy %.9g\\n",difference,energy);
    std::printf("Host graph extended Low End floating peak %.9g\\n",peak);
    return difference<=1e-5 && energy>0 && peak>1 ? 0 : 7;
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

        assert faust_libraries(pure / "work/build/faust") == {}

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
    check_sc_vst(tools, fc, Path(sc_vst).resolve())
    check_effect_chain(tools, fc)
    check_sidechain(tools, fc)
    check_circuit_sidechain(tools, fc)
    check_parameter_links(tools)
    check_modulation(tools, fc)
    check_stereo_modulation(tools, fc)
    check_gain_domain(tools, fc)
    check_boost_catalogue(tools, fc)

def check_parameter_links(tools):
    """The processor automates exposed values. A later source changes the effective target, never its base."""
    js = """
import { hostModel } from './engine/src/session/host-model.js';
import { copyCircuit, CircuitContent } from './engine/src/session/circuit-model.js';
import { portableGraph } from './engine/src/session/portable-graph.js';
const model = copyCircuit(hostModel(2,['faust.lowendboostextended','faust.lowendboostextended']));
const [target,source] = model.lanes.find(l => l.kind === 'bus').steps;
target.parameterLinks = [{targetControl:'Boost',sourceControl:'Frequency',sourceStep:source.id,depth:-10}];
console.log(JSON.stringify(portableGraph(CircuitContent.parse(model))));
"""
    graph = json.loads(subprocess.check_output(
        ["node", "--input-type=module", "-e", js], cwd=ROOT, text=True, timeout=60))
    with tempfile.TemporaryDirectory() as directory:
        out = Path(directory)
        # No DSP is required to exercise the generated host value table.
        write_graph_data(graph, [{}], out)
        cpp = out / "parameter_links.cpp"
        cpp.write_text("""
#include "GraphValues.h"
#include <cassert>
int main() {
    graph::Values v;
    static_assert(graph::opCount == 3 && graph::ops[0].kind == graph::Sidechain);
    int a = graph::Values::find(2, "Frequency");
    int b = graph::Values::find(1, "Boost");
    assert(a >= 0 && b >= 0);
    v.at(b) = 8;
    v.at(a) = 20;  assert(v[b] == 8);
    v.at(a) = 260; assert(v[b] == 3);
    v.at(a) = 500; assert(v[b] == 0);
    v.at(b) = 24;  assert(v[b] == 14);
    v.at(a) = 20;  assert(v[b] == 24);
}
""", encoding="utf-8")
        exe = out / "parameter_links.exe"
        subprocess.run(["g++", "-std=c++17", "-O2", "-I", ROOT / "experiments/qt-faust/portable",
                        "-I", out, "-I", tools["include"], cpp, "-o", exe], check=True, timeout=120)
        subprocess.run([exe], check=True, timeout=30)


def check_effect_chain(tools, fc):
    """Run the standalone audio factory with a modulated spectral insert, without a host clock."""
    js = """
import { hostModel } from './engine/src/session/host-model.js';
import { portableModel } from './engine/src/session/portable.js';
const modulation = [{source:'lfo', parameter:'etendue', rateHz:2, depth:4}];
const content = hostModel(2, [{id:'scvst.acid23', modulation}], 'standalone');
console.log(JSON.stringify(portableModel({content}).graph));
"""
    graph = json.loads(subprocess.check_output(
        ["node", "--input-type=module", "-e", js], cwd=ROOT, text=True, timeout=60))
    src = ROOT / "experiments/qt-faust/portable"
    with tempfile.TemporaryDirectory() as directory:
        out = Path(directory)
        controls = generate_dsps(graph["defs"], out / "work", out, "not-a-sclang", tools["faust"], tools["lib"], fc)
        write_graph_data(graph, controls, out)
        exe = out / "chain.exe"
        subprocess.run(["g++", "-std=c++17", "-O2", "-ffp-contract=off", "-I", src, "-I", out,
                        "-I", tools["include"], src / "Audio.cpp", src / "test_effect_chain.cpp", *spectral_fft.flags(out), "-o", exe],
                       check=True, timeout=180)
        subprocess.run([exe], check=True, timeout=30)


def check_sidechain(tools, fc):
    """External key routing with the existing input compressor; SDK activation is a separate host test."""
    js = """
import { hostModel } from './engine/src/session/host-model.js';
import { portableModel } from './engine/src/session/portable.js';
const content = hostModel(Number(process.argv[1]), ['inputCompressor']);
content.lanes[0].steps[0].settings.bypass = false;
console.log(JSON.stringify(portableModel({content}).graph));
"""
    for width in (1, 2):
        graph = json.loads(subprocess.check_output(
            ["node", "--input-type=module", "-e", js, str(width)], cwd=ROOT, text=True, timeout=60))
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            out = root / "out"
            out.mkdir()
            controls = generate_dsps(graph["defs"], root / "work", out, tools["sclang"], tools["faust"], tools["lib"], fc)
            write_graph_data(graph, controls, out)
            if width == 1:  # Same topology invariant for both main arrangements.
                invalid = copy.deepcopy(graph)
                del invalid["host"]["sidechain"]
                try:
                    build_tables(invalid, controls)
                except ValueError:
                    pass
                else:
                    raise AssertionError("Missing external key accepted")
            exe = out / "check.exe"
            cpp = ROOT / "experiments/qt-faust/portable/test_host_sidechain.cpp"
            subprocess.run(["g++", "-std=c++17", "-O2", "-ffp-contract=off", "-I", ROOT / "experiments/qt-faust/portable",
                            "-I", out, "-I", tools["include"], cpp, "-o", exe], check=True, timeout=120)
            rates = (48000,) if width == 1 else (44100, 48000, 96000)
            for rate in rates:
                subprocess.run([exe, str(rate)], check=True, timeout=30)


def check_circuit_sidechain(tools, fc):
    """Actual stereo host circuit versus the historical compressor with linked external key."""
    js = """
import {newCircuit, CircuitContent} from './engine/src/session/circuit-model.js';
import {hostModel, insertHostEffect} from './engine/src/session/host-model.js';
import {portableGraph} from './engine/src/session/portable-graph.js';
const content = newCircuit('vst3');
const [entry, exit] = content.lanes;
const dest = laneId => ({kind:'lane',laneId,levelDb:0,mute:false,
                         channelMap:[{from:1,to:1},{from:2,to:2}]});
const transit = {kind:'bus',id:'compress',name:'Compression',width:2,revision:1,steps:[],destinations:[dest(exit.id)]};
entry.destinations = [dest(transit.id)];
content.lanes.push(transit);
insertHostEffect(content,transit,'inputCompressor',2).settings.bypass = false;
const legacy = hostModel(2,['inputCompressor']);
legacy.lanes[0].steps[0].settings.bypass = false;
const graph = portableGraph(CircuitContent.parse(content));
console.log(JSON.stringify({graph,legacy:portableGraph(legacy)}));
"""
    data = json.loads(subprocess.check_output(
        ["node", "--input-type=module", "-e", js], cwd=ROOT, text=True, timeout=60))
    graph, legacy = data["graph"], data["legacy"]
    assert graph["host"]["sidechain"]["width"] == 2 and legacy["host"]["sidechain"]["width"] == 1
    # The second class is only the oracle; no processing step refers to it.
    graph["defs"].extend(legacy["defs"])
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        out = root / "out"
        out.mkdir()
        controls = generate_dsps(graph["defs"], root / "work", out, tools["sclang"], tools["faust"], tools["lib"], fc)
        write_graph_data(graph, controls, out)
        exe = out / "check.exe"
        cpp = ROOT / "experiments/qt-faust/portable/test_host_sidechain.cpp"
        subprocess.run(["g++", "-std=c++17", "-O2", "-ffp-contract=off", "-I", ROOT / "experiments/qt-faust/portable",
                        "-I", out, "-I", tools["include"], cpp, "-o", exe], check=True, timeout=120)
        for rate in (44100, 48000, 96000):
            subprocess.run([exe, str(rate)], check=True, timeout=30)


def check_sc_vst(tools, fc, sc_vst):
    """The admitted direct sources compile and run through the one host graph."""
    catalogue = json.loads((ROOT / "engine/src/contract/faust-dsp.json").read_text(encoding="utf-8"))
    sc = json.loads((ROOT / "engine/src/contract/sc-dsp.json").read_text(encoding="utf-8"))
    available = {fx["id"] for fx in sc["effects"] if fx["vst3"]} | {fx["id"] for fx in catalogue["effects"]}
    proofs = {}
    for bank in ("acid-macro-20261227", "direct-native", "filter-double-20261229"):
        file = ROOT / f"docs/audits/sc-vst-{bank}.json"
        digest = sha(file, canonical_text=True)
        evidence = json.loads(file.read_text(encoding="utf-8"))
        equivalents = evidence.get("equivalents", {})
        assert set(equivalents.values()) <= available
        for result in evidence["results"]:
            if result["source"] not in equivalents and all(s["pass"] for s in result.get("compilerQualification", result)["scenarios"].values()):
                proofs[result["source"]] = digest
    pilot = ROOT / "docs/audits/sc-vst-eight.json"
    digest = sha(pilot, canonical_text=True)
    spectral_sources = {fx["provenance"]["path"]: fx["descriptor"]["spectral"]
                        for fx in catalogue["effects"] if fx["descriptor"].get("spectral")}
    assert len(spectral_sources) == 6
    for result in json.loads(pilot.read_text(encoding="utf-8"))["results"]:
        path = result["source"]
        assert path not in proofs
        spectral = path in spectral_sources
        scenarios = result["scenarios"]
        assert scenarios and (not spectral or len(scenarios) == 20), path
        tolerance = result["comparison"]["tolerance"]
        if spectral:
            assert result["spectral"] == spectral_sources[path]
            assert result["comparison"] == {"metric": "waveform", "tolerance": 1e-5}
        failed = []
        for name, scenario in scenarios.items():
            passed = scenario["passed" if spectral else "pass"]
            assert passed is (0 <= scenario["score"] <= tolerance), (path, name)
            if not passed:
                failed.append(name)
        assert not failed, (path, failed)
        proofs[path] = digest
    for fx in catalogue["effects"]:
        origin = fx.get("provenance", {})
        if origin.get("repository") == "timox/SC-VST":
            path = origin["path"]
            assert sha(sc_vst / path, canonical_text=True) == origin["originalSha256"], path
            assert "comparisonSha256" not in origin, fx["id"]
            assert proofs.pop(path) == origin["qualificationSha256"], fx["id"]
    assert not proofs, proofs
    for bank in ("Direct", "Acid"):
        check_bank(tools, fc, sc_vst, bank)


def check_bank(tools, fc, sc_vst, bank):
    js = """
import { hostModel } from './engine/src/session/host-model.js';
import { portableModel } from './engine/src/session/portable.js';
import { nativeFaustEffect, nativeFaustFields } from './engine/src/contract/faust-dsp.js';
import catalog from './engine/src/contract/faust-dsp.json' with {type:'json'};
import { buildParameterCatalog } from './engine/src/contract/descriptors.js';
const bank = process.argv[1];
const effects = catalog.effects.filter(e => e.provenance?.repository === 'timox/SC-VST' && e.category === bank);
if (!effects.length) throw Error('No qualified bank entries');
// Quantize the probe before the attenuating stages of the serial test circuit.
effects.sort((a,b) => Number(b.id === 'scvst.direct.quantification') - Number(a.id === 'scvst.direct.quantification'));
const ids = effects.map(e => e.id);
const sheets = buildParameterCatalog().source.lp.scDsp;
for (const id of ids) {
  const fields = nativeFaustFields(nativeFaustEffect(id));
  if ((bank === "Acid" && fields.length !== 8) || fields.some(p => p.role === 'transport')) throw Error('Transport leaked into atelier');
  const sheet = sheets[id];
  if (!sheet?.vst3 || sheet.engine !== 'faust' || sheet.parameters.map(p=>p.name).join() !== fields.map(p=>p.id).join())
    throw Error('DSP absent or incompatible in shared dictionary');
  try { hostModel(1,[id]); throw Error('mono accepted'); } catch(e) { if(e.message === 'mono accepted') throw e; }
}
const {graph} = portableModel({content: hostModel(2,ids)});
console.log(JSON.stringify({graph, ids, opts: effects.map(e=>e.descriptor.compilerEnvironment || {})}));
"""
    data = json.loads(subprocess.check_output(["node", "--input-type=module", "-e", js, bank], cwd=ROOT, text=True, timeout=60))
    graph, ids = data["graph"], data["ids"]
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        out = root / "out"
        out.mkdir()
        identity = {"modelSha256": hashlib.sha256(json.dumps(graph).encode()).hexdigest(), "toolchain": tools}
        record = {**identity, "faust": []}
        work = root / "work"
        plan = prepare_faust(work, prepare_dsps(graph["defs"], work, "not-a-sclang", fc))
        controls = compile_dsps(graph["defs"], plan, out, tools["faust"], tools["lib"], record=record)
        validate_model_compilation({**identity, "faustInvocations": record["faust"]}, record, plan)
        calls = [call for call in record["faust"] if call["source"].startswith("d") and call["source"][1:-4].isdigit()]
        assert len(controls) == len(ids) == len(calls)
        assert [call.get("environment", {}) for call in calls] == data["opts"]
        acid = bank == "Acid"
        assert all(("hostBpm" in c) == acid and "-ftz" in call["argv"] for c, call in zip(controls, calls))
        points = [(0, i) for i in range(len(ids))]
        tables = write_graph_data(graph, controls, out, points)
        assert not any(n in {"hostBpm", "hostPhase", "hostPositioned"} for n, _ in tables["values"])
        assert len(tables["controls"]) == (8 * len(ids) if acid else sum(map(len, controls)))
        invalid = copy.deepcopy(graph)
        invalid["lanes"][0]["ops"][0]["args"]["hostBpm"] = 140
        try:
            build_tables(invalid, controls)
        except ValueError:
            pass
        else:
            raise AssertionError("Transport accepted as a model parameter")
        cpp = out / "bank.cpp"
        cpp.write_text(r'''#include "Graph.h"
#include "direct/Transport.h"
#include <array>
#include <chrono>
#include <cstdio>
int main() {
    graph::Values shared;
    graph::Executor executor(shared, 48000);
    std::array<std::unique_ptr<dsp>, defCount> ref;
    std::array<MapUI, defCount> ui;
    for (int i=0;i<defCount;++i) {
        ref[i].reset(makeDef(i)); ref[i]->init(48000); ref[i]->buildUserInterface(&ui[i]);
        if(graph::Values::find(i,"hostBpm")>=0 || graph::Values::find(i,"hostPhase")>=0 || graph::Values::find(i,"hostPositioned")>=0) return 1;
    }
    float a[2][64]{}, b[2][64]{}, input[2][64]{}, output[2][64]{};
    float* src[]={input[0],input[1]}, *out[]={output[0],output[1]};
    constexpr bool acid = IS_ACID;
    if (!acid) {
        // The Direct preset starts with muted LPF gain and four quantization levels.
        for(int i=0;i<defCount;++i) {
            int gain=graph::Values::find(i,"gain"), levels=graph::Values::find(i,"niveaux");
            if(gain>=0) shared.at(gain)=1;
            if(levels>=0) shared.at(levels)=256;
        }
    }
    if(acid && executor.process(src,out,2,64)) return 2; // Missing context must not silently run free.
    std::array<double,defCount> energy{};
    double error=0, elapsed=0, slowest=0;
    for(int block=0;block<1500;++block) {
        float transport[3];
        // Actual SC-VST ABI conversion, not a local clock implementation.
        timox::scfx::Transport clock;
        int offset=block*64;
        if(block>=100 && block<750) clock={140,-1,true};
        if(block>=750) {clock={170,7.5,true}; offset=(block-750)*64;}
        clock.write(transport,offset,48000);
        if(acid && (block==300 || block==900)) {
            int i=block==300 ? 0 : defCount-1;
            int value=graph::Values::find(i,"bpm");
            if(value<0) return 3;
            shared.at(value)=120;
        }
        for(int j=0;j<64;++j) {
            input[0][j]=0.2f*std::sin((block*64+j)*0.0109f);
            input[1][j]=0.15f*std::cos((block*64+j)*0.0166f);
        }
        const auto start=std::chrono::steady_clock::now();
        if(!executor.process(src,out,2,64,acid ? transport : nullptr)) return 4;
        const auto us=std::chrono::duration<double,std::micro>(std::chrono::steady_clock::now()-start).count();
        elapsed+=us;slowest=std::max(slowest,us);
        for(int i=0;i<defCount;++i) {
            for(const auto*name=defControls[i]; **name; ++name) {
                auto *zone=ui[i].getParamZone(*name);
                const int v=graph::Values::find(i,*name);
                if(v>=0) *zone=shared[v];
                else if(std::strcmp(*name,"hostBpm")==0) *zone=transport[0];
                else if(std::strcmp(*name,"hostPhase")==0) *zone=transport[1];
                else if(std::strcmp(*name,"hostPositioned")==0) *zone=transport[2];
                else return 5;
            }
            float* from[]={i==0?input[0]:i%2? a[0]:b[0], i==0?input[1]:i%2?a[1]:b[1]};
            float* to[]={i%2?b[0]:a[0],i%2?b[1]:a[1]};
            ref[i]->compute(64,from,to);
            // Same existing fully-wet insert mixing arithmetic (not raw DSP-only output).
            for(int c=0;c<2;++c) for(int j=0;j<64;++j) to[c][j]=from[c][j]+(to[c][j]-from[c][j]);
            for(int c=0;c<2;++c) for(int j=0;j<64;++j) {
                const float v=executor.point(i,c)[j], expected=to[c][j];
                if(!std::isfinite(v)||!std::isfinite(expected)) return 6;
                error=std::max(error,double(std::abs(v-expected)));
                energy[i]+=double(v)*v;
            }
        }
    }
    std::printf("SC-VST host graph max error %.9g, average %.3f us/block, maximum %.3f us/block\n",error,elapsed/1500,slowest);
    for(double e:energy) {std::printf("stage energy %.9g\n",e); if(!(e>0)) return 7;}
    return error<=1e-5 ? 0 : 8;
}
''', encoding="utf-8")
        exe = out / "bank.exe"
        subprocess.run(["g++", "-std=c++17", "-O2", "-ffp-contract=off", "-I", ROOT / "experiments/qt-faust/portable",
                        "-DIS_ACID=" + str(int(acid)), "-I", out, "-I", tools["include"], "-I", sc_vst, cpp, *spectral_fft.flags(out), "-o", exe], check=True, timeout=180)
        subprocess.run([exe], check=True, timeout=60)


def check_modulation(tools, fc):
    """Compile exactly the atelier's native modulation plan and compare to the unmodified programs."""
    js = """
import { hostModel } from './engine/src/session/host-model.js';
import { portableModel } from './engine/src/session/portable.js';
import { nativeFaustEffect } from './engine/src/contract/faust-dsp.js';
const m=(parameter,rateHz,depth)=>({source:'lfo',parameter,rateHz,depth});
const e=(parameter,attackMs,releaseMs,depth)=>({source:"envelope",parameter,attackMs,releaseMs,depth});
const effects=[
 {id:'faust.lowend',modulation:[e('mix',10,100,80),e('punch',30,200,-10),m('threshold',2,2)]},
 {id:'faust.lowend',modulation:[m('threshold',2,0),e('punch',30,200,2),e('mix',10,100,0)]},
 {id:'scvst.acid01',modulation:[m('niveau',2,.2)]},
 {id:'scvst.acid17',modulation:[e('niveau',10,100,.2)]}
];
const {graph}=portableModel({content:hostModel(2,effects)});
const {graph: original}=portableModel({content:hostModel(2,effects.map(e=>e.id))});
// The sample oracle uses each original parameter's canonical domain.
const bounds = [['faust.lowend','mix'], ['faust.lowend','punch'],
                ['faust.lowend','threshold'], ['scvst.acid01','niveau'], ['scvst.acid17','niveau']].map(([id,key]) => {
  const {min,max}=nativeFaustEffect(id).descriptor.parameters.find(p=>p.id===key);
  return [min,max];
});
console.log(JSON.stringify({graph, original:original.defs, bounds}));
"""
    data = json.loads(subprocess.check_output(
        ["node", "--input-type=module", "-e", js], cwd=ROOT, text=True, timeout=60))
    graph, original = data["graph"], data["original"]
    assert len(graph["defs"]) == len(original) == 3
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        out = root / "out"
        out.mkdir()
        record = {"faust": []}
        # Original classes are reference-only. The graph references only the requested modulated classes.
        controls = generate_dsps(graph["defs"] + original, root / "work", out, "not-a-sclang",
                                 tools["faust"], tools["lib"], fc, record=record)
        assert controls[0].keys() - controls[3].keys() == {"modDepth_mix", "modDepth_punch", "modDepth_threshold"}
        assert all(controls[i].keys() - controls[i+3].keys() == {"modDepth_niveau"} for i in (1, 2))
        assert record["faust"][2].get("environment") == record["faust"][5].get("environment") == {"FAUST_OPT": "FAUST_SIG_NO_NORM"}
        assert not any(call.get("environment") for i, call in enumerate(record["faust"]) if i not in (2, 5))
        write_graph_data(graph, controls[:3], out)
        # The oracle uses the official envelope and oscillator, not local reimplementations.
        oscillator = out / "mod-oracle.dsp"
        oscillator.write_text('import("stdfaust.lib");\nprocess = _ <: an.amp_follower_ar(0.01,0.1), an.amp_follower_ar(0.03,0.2), (! : os.osc(2));\n', encoding="utf-8")
        subprocess.run([tools["faust"], "-I", tools["lib"], "-single", "-cn", "ModOsc",
                        oscillator, "-o", out / "ModOsc.hpp"], check=True, timeout=60)
        cpp = out / "check.cpp"
        bounds = ", ".join("{" + ", ".join(f"{float(value)!r}f" for value in pair) + "}"
                           for pair in data["bounds"])
        cpp.write_text(r'''#include "Graph.h"
#include "ModOsc.hpp"
#include <cstdio>
#include <chrono>
#include <cmath>

int main() {
    constexpr float bounds[][2] = {BOUNDS};
    for(int sr: {44100,48000,96000}) {
        graph::Values shared, otherValues;
        graph::Executor full(shared,sr), parts(otherValues,sr);
        ModOsc osc;
        std::array<std::unique_ptr<dsp>,4> refs;
        for(int i=0;i<4;i++) refs[i].reset(makeDef(i < 2 ? 3 : i+2));
        std::array<MapUI,4> ui;
        osc.init(sr);
        for(int i=0;i<4;i++){refs[i]->init(sr); refs[i]->buildUserInterface(&ui[i]);}
        double maxerr=0,part=0,energy=0,elapsed=0,envMax=0,releaseStart=0,releaseEnd=0;
        for(int block=0;block<1500;block++){
            float input[3][64],x[2][64],y[2][64],cv[3][64],m[2],n[2];
            const bool aux=block>=300 && block<1000;
            float *in[]={input[0],input[1],aux?input[2]:nullptr}, *out[]={x[0],x[1]}, *mod[]={cv[0],cv[1],cv[2]};
            float tr[]={block<750?140.f:170.f, float(block%375)/375.f, 1.f};
            for(int j=0;j<64;j++){
                const auto t=block*64+j;
                input[0][j]=.2f*std::sin(t*.0109f);
                input[1][j]=.15f*std::cos(t*.0166f);
                input[2][j]=aux?float(.9*std::sin(t*.0159)*(block%200<100?1:.1)):0.f;
            }
            float *key[]={input[2]};
            osc.compute(64,key,mod);
            if(block==1000) releaseStart=cv[0][63];
            if(block==1499) releaseEnd=cv[0][63];
            if(block==300 || block==900){
                for(auto *v: {&shared,&otherValues}) {
                    v->at(graph::Values::find(0,"modDepth_mix"))=block==300?-40.f:0.f;
                    v->at(graph::Values::find(1,"modDepth_punch"))=block==300?8.f:0.f;
                    v->at(graph::Values::find(2,"modDepth_niveau"))=block==300?-.4f:0.f;
                    v->at(graph::Values::find(3,"modDepth_niveau"))=block==300?-.3f:0.f;
                }
            }
            const auto time=std::chrono::steady_clock::now();
            if(!full.process(in,out,2,64,tr)) return 1;
            elapsed+=std::chrono::duration<double,std::micro>(std::chrono::steady_clock::now()-time).count();
            int offset=0;
            for(int count: {17,1,29,17}){
                float* si[]={input[0]+offset,input[1]+offset,aux?input[2]+offset:nullptr},*so[]={y[0]+offset,y[1]+offset};
                if(!parts.process(si,so,2,count,tr)) return 2;
                offset+=count;
            }
            for(int i=0;i<4;i++){
                for(auto &entry:ui[i].getLabelMap()){
                    const int value=graph::Values::find(i,entry.first.c_str());
                    if(value>=0) *entry.second=shared[value];
                    else if(entry.first=="hostBpm") *entry.second=tr[0];
                    else if(entry.first=="hostPhase") *entry.second=tr[1];
                    else if(entry.first=="hostPositioned") *entry.second=tr[2];
                    else return 3;
                }
            }
            auto effective=[&](int i,const char* key,const char* depth,float v,const float (&range)[2]){
                return std::clamp(shared[graph::Values::find(i,key)] + shared[graph::Values::find(i,depth)] * v,range[0],range[1]);
            };
            for(int j=0;j<64;j++){
                for(int i=0;i<2;i++){
                    *ui[i].getParamZone("mix")=effective(i,"mix","modDepth_mix",cv[0][j],bounds[0]);
                    *ui[i].getParamZone("punch")=effective(i,"punch","modDepth_punch",cv[1][j],bounds[1]);
                    *ui[i].getParamZone("threshold")=effective(i,"threshold","modDepth_threshold",cv[2][j],bounds[2]);
                }
                *ui[2].getParamZone("niveau")=effective(2,"niveau","modDepth_niveau",cv[2][j],bounds[3]);
                *ui[3].getParamZone("niveau")=effective(3,"niveau","modDepth_niveau",cv[0][j],bounds[4]);
                if(block<300 && (cv[0][j]!=0 || cv[1][j]!=0))return 6;
                envMax=std::max(envMax,double(cv[0][j]));
                m[0]=input[0][j];m[1]=input[1][j];
                float* from[]={m,m+1}, *to[]={n,n+1};
                for(auto &ref:refs){ref->compute(1,from,to);for(int k=0;k<2;k++)m[k]+=(n[k]-m[k]);}
                for(int k=0;k<2;k++){
                    if(!std::isfinite(x[k][j])||!std::isfinite(m[k]))return 4;
                    maxerr=std::max(maxerr,double(std::abs(x[k][j]-m[k])));
                    part=std::max(part,double(std::abs(x[k][j]-y[k][j])));
                    energy+=x[k][j]*x[k][j];
                }
            }
        }
        printf("%d Hz graph vs original sample oracle %.9g, partitions %.9g, energy %.9g, env max %.9g, release %.9g -> %.9g, mean %.3f us/block\n",sr,maxerr,part,energy,envMax,releaseStart,releaseEnd,elapsed/1500);
        if(maxerr>1e-5||part!=0||energy<=0||envMax<=0||releaseStart<=0||releaseEnd>=releaseStart)return 5;
    }
}
'''.replace("BOUNDS", bounds), encoding="utf-8")
        exe = out / "check.exe"
        subprocess.run(["g++", "-std=c++17", "-O2", "-ffp-contract=off", "-I", ROOT / "experiments/qt-faust/portable",
                        "-I", out, "-I", tools["include"], cpp, "-o", exe], check=True, timeout=180)
        subprocess.run([exe], check=True, timeout=60)


def check_stereo_modulation(tools, fc):
    """New 2+2->2 circuit: actual catalogue DSP, compared to its historical mono-key generator."""
    js = """
import {hostModel, insertHostEffect} from './engine/src/session/host-model.js';
import {newCircuit, CircuitContent} from './engine/src/session/circuit-model.js';
import {portableGraph} from './engine/src/session/portable-graph.js';
const selection = {id:'faust.lowend',modulation:[
  {source:'envelope',parameter:'mix',attackMs:10,releaseMs:100,depth:-40},
  {source:'envelope',parameter:'punch',attackMs:30,releaseMs:200,depth:10},
  {source:'lfo',parameter:'threshold',rateHz:2,depth:2}
]};
const circuit = newCircuit('vst3');
const [entry, exit] = circuit.lanes;
const transit = {kind:'bus',id:'transit',name:'Transit',revision:1,width:2,steps:[],
  destinations:entry.destinations};
entry.destinations=[{...entry.destinations[0],laneId:transit.id}];
circuit.lanes.push(transit);
const step=insertHostEffect(circuit,transit,selection,2);
Object.assign(step.values,{punch:12,sustain:-8,ratio:3,threshold:-36,mix:60});
const graph=portableGraph(CircuitContent.parse(circuit));
const legacy=portableGraph(hostModel(2,[selection]));
console.log(JSON.stringify({graph,legacy:legacy.defs}));
"""
    data = json.loads(subprocess.check_output(
        ["node", "--input-type=module", "-e", js], cwd=ROOT, text=True, timeout=60))
    graph, legacy = data["graph"], data["legacy"]
    assert graph["host"]["sidechain"]["width"] == 2 and len(graph["defs"]) == len(legacy) == 1
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        out = root / "out"
        out.mkdir()
        controls = generate_dsps(graph["defs"] + legacy, root / "work", out, "not-a-sclang",
                                 tools["faust"], tools["lib"], fc)
        assert controls[0] == controls[1]
        write_graph_data(graph, controls[:1], out)
        cpp = out / "stereo.cpp"
        cpp.write_text(r'''#include "Graph.h"
#include <cstdio>
#include <cmath>

int main() {
    static_assert(graph::inputCount==4 && graph::outputCount==2 && graph::opCount==2);
    static_assert(graph::ops[0].kind==graph::Sidechain && graph::ops[1].kind==graph::Dsp);
    for (int sr : {44100,48000,96000}) {
        graph::Values values, divided;
        graph::Executor full(values,sr), parts(divided,sr);
        std::unique_ptr<dsp> mono(makeDef(1)), absent(makeDef(1));
        if(mono->getNumInputs()!=3 || absent->getNumInputs()!=3) return 1;
        MapUI ui, silent;
        mono->init(sr); absent->init(sr);
        mono->buildUserInterface(&ui); absent->buildUserInterface(&silent);
        for(auto name=defControls[0];**name;++name) {
            const int index=graph::Values::find(1,*name);
            if(index<0 || !ui.getParamZone(*name) || !silent.getParamZone(*name)) return 2;
            *ui.getParamZone(*name)=*silent.getParamZone(*name)=values[index];
        }
        double error=0, partition=0, delta[6]{};
        for(int phase=0;phase<6;++phase) {
            // Absent, left only, right only, opposed polarity, depth zero, absent again.
            if(phase>=4) {
                for(auto setting : {std::pair{"modDepth_mix",-40.f}, {"modDepth_punch",10.f}}) {
                    const int index=graph::Values::find(1,setting.first);
                    values.at(index)=divided.at(index)=*ui.getParamZone(setting.first)=*silent.getParamZone(setting.first)=phase==4?0:setting.second;
                }
            }
            // Let the declared attack/release and the original smoothing settle,
            // including at 96 kHz. Absence does not forcibly clear DSP state.
            const int blocks=phase==5?3000:1000;
            for(int block=0;block<blocks;++block) {
                float input[4][64]{}, key[64]{}, zero[64]{}, a[2][64]{}, b[2][64]{}, oracle[2][64]{}, baseline[2][64]{};
                float *in[]{input[0],input[1],phase==0||phase==5?nullptr:input[2],phase==0||phase==5?nullptr:input[3]};
                float *refIn[]{input[0],input[1],key}, *baseIn[]{input[0],input[1],zero};
                float *outA[]{a[0],a[1]}, *refOut[]{oracle[0],oracle[1]}, *baseOut[]{baseline[0],baseline[1]};
                for(int j=0;j<64;++j) {
                    const int t=block*64+j;
                    input[0][j]=.35f*std::sin(t*.015f);
                    input[1][j]=.29f*std::cos(t*.018f);
                    const float k=.8f*std::sin(t*.013f);
                    if(phase==1||phase==3||phase==4) input[2][j]=k;
                    if(phase==2||phase==3||phase==4) input[3][j]=-k;
                    // Same linked peak detector as the authoritative Low End source, fed to the historical mono key.
                    key[j]=std::max(std::abs(input[2][j]),std::abs(input[3][j]));
                }
                if(!full.process(in,outA,2,64)) return 3;
                int offset=0;
                for(int count : {17,1,29,17}) {
                    float* pi[]{in[0]+offset,in[1]+offset,in[2]?in[2]+offset:nullptr,in[3]?in[3]+offset:nullptr};
                    float* po[]{b[0]+offset,b[1]+offset};
                    if(!parts.process(pi,po,2,count)) return 4;
                    offset+=count;
                }
                mono->compute(64,refIn,refOut); absent->compute(64,baseIn,baseOut);
                for(int c=0;c<2;++c) for(int j=0;j<64;++j) {
                    if(!std::isfinite(a[c][j])) return 5;
                    const float y=input[c][j]+(oracle[c][j]-input[c][j]);
                    error=std::max(error,double(std::abs(a[c][j]-y)));
                    partition=std::max(partition,double(std::abs(a[c][j]-b[c][j])));
                    const float silentValue=input[c][j]+(baseline[c][j]-input[c][j]);
                    if(block>=blocks-100) delta[phase]=std::max(delta[phase],double(std::abs(a[c][j]-silentValue)));
                }
            }
        }
        printf("Stereo key Low End 2+2->2 %d Hz: oracle %.9g, partitions %.9g, absent %.9g, L %.9g, R %.9g, opposed %.9g, zero %.9g, absent after %.9g\n",
               sr,error,partition,delta[0],delta[1],delta[2],delta[3],delta[4],delta[5]);
        if(error>1e-5 || partition!=0 || delta[0]>1e-5 || delta[1]<.001 || delta[2]<.001 ||
           delta[3]<.001 || delta[4]>1e-5 || delta[5]>1e-5) return 6;
    }
}
''', encoding="utf-8")
        exe = out / "stereo.exe"
        subprocess.run(["g++", "-std=c++17", "-O2", "-ffp-contract=off", "-I", ROOT / "experiments/qt-faust/portable",
                        "-I", out, "-I", tools["include"], cpp, "-o", exe], check=True, timeout=180)
        subprocess.run([exe], check=True, timeout=60)


def check_gain_domain(tools, fc):
    """Explicit model-design gain domains on the same Volume seul implementation."""
    js = """
import {hostModel, HostContent} from './engine/src/session/host-model.js';
import {portableModel} from './engine/src/session/portable.js';
import scDsp from './engine/src/contract/sc-dsp.json' with {type:'json'};
const id='variant-'+scDsp.effects.find(e=>e.id==='scmixer.volume').uuid;
const content=HostContent.parse(hostModel(2,[id,{id,gainMax:8},{id,gainMax:64}]));
console.log(JSON.stringify(portableModel({content}).graph));
"""
    graph = json.loads(subprocess.check_output(
        ["node", "--input-type=module", "-e", js], cwd=ROOT, text=True, timeout=60))
    assert [op["controls"][0]["max"] for op in graph["lanes"][0]["ops"]] == [1, 8, 64]
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        out = root / "out"
        out.mkdir()
        controls = generate_dsps(graph["defs"], root / "work", out, tools["sclang"], tools["faust"], tools["lib"], fc)
        write_graph_data(graph, controls, out)
        cpp = out / "gain.cpp"
        cpp.write_text(r'''
#include "Graph.h"
#include <cstdio>
#include <cmath>
#include <algorithm>
int main() {
    int indices[] = {graph::Values::find(0,"mxVar0"),graph::Values::find(1,"mxVar0"),graph::Values::find(2,"mxVar0")};
    if (indices[0]<0 || indices[1]<0 || indices[2]<0 || indices[0]==indices[1] ||
        indices[1]==indices[2] || indices[0]==indices[2]) return 1;
    for (int sr : {44100,48000,96000}) {
        graph::Values v; graph::Executor executor(v,sr);
        for (auto scenario : {std::pair{.5f,1.f},std::pair{4.f,1.f},std::pair{.5f,8.f},std::pair{.5f,64.f}}) {
            float amp=scenario.first, gain=scenario.second;
            v.at(indices[1])=gain==8.f?gain:1.f;
            v.at(indices[2])=gain==64.f?gain:1.f;
            float a[2][64], b[2][64]; float* src[]={a[0],a[1]}, *dst[]={b[0],b[1]};
            float peak=0.f, error=0.f;
            for(int block=0;block<500;block++) {
                for (int j=0;j<64;j++) { a[0][j]=amp; a[1][j]=-amp; }
                executor.process(src,dst,2,64);
                if(block>=400) for(int c=0;c<2;c++) for(int j=0;j<64;j++) {
                    if(!std::isfinite(b[c][j])) return 2;
                    peak=std::max(peak,std::abs(b[c][j]));
                    error=std::max(error,std::abs(b[c][j]-a[c][j]*gain));
                }
            }
            printf("%d Hz input %.3g explicit gain %.3g peak %.9g error %.9g\n",sr,amp,gain,peak,error);
            if(error>1e-6f) return 3;
        }
    }
}
''', encoding="utf-8")
        exe = out / "gain.exe"
        subprocess.run(["g++", "-std=c++17", "-O2", "-ffp-contract=off", "-I", ROOT / "experiments/qt-faust/portable",
                        "-I", out, "-I", tools["include"], cpp, "-o", exe], check=True, timeout=120)
        subprocess.run([exe], check=True, timeout=30)

def check_boost_catalogue(tools, fc):
    # Source gain/response is qualified in SC-DSP. Exercise only the actual
    # portable definition, its control bindings and the common executor here.
    js = """
import {hostModel, HostContent} from './engine/src/session/host-model.js';
import {portableModel} from './engine/src/session/portable.js';
const content=HostContent.parse(hostModel(2,['faust.lowendboostextended']));
console.log(JSON.stringify(portableModel({content}).graph));
"""
    graph = json.loads(subprocess.check_output(
        ["node", "--input-type=module", "-e", js], cwd=ROOT, text=True, timeout=60))
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        out = root / "out"
        out.mkdir()
        controls = generate_dsps(graph["defs"], root / "work", out, "not-a-sclang",
                                 tools["faust"], tools["lib"], root / "no-translator")
        write_graph_data(graph, controls, out)
        cpp = out / "boost.cpp"
        cpp.write_text(r'''
#include "Graph.h"
#include <cstdio>
#include <cmath>
#include <memory>
int main() {
    graph::Values values;
    graph::Executor executor(values,48000);
    std::unique_ptr<dsp> reference(makeDef(0));
    reference->init(48000);
    MapUI ui;
    reference->buildUserInterface(&ui);
    for (auto setting : {std::pair{"Boost",36.f}, {"Focus",2.f}, {"Frequency",440.f}}) {
        const int index=graph::Values::find(0,setting.first);
        auto zone=ui.getParamZone(setting.first);
        if(index<0 || !zone) return 1;
        values.at(index)=setting.second;
        *zone=setting.second;
    }
    float a[2][64], b[2][64], c[2][64];
    float* src[]={a[0],a[1]}, *dst[]={b[0],b[1]}, *expected[]={c[0],c[1]};
    float peak=0.f, error=0.f;
    for(int block=0;block<500;block++) {
        for(int j=0;j<64;j++) {
            a[0][j]=.1f*std::sin((block*64+j)*6.28318530718f*440.f/48000.f);
            a[1][j]=.4f*std::cos((block*64+j)*6.28318530718f*440.f/48000.f);
        }
        executor.process(src,dst,2,64);
        reference->compute(64,src,expected);
        for(int k=0;k<2;k++) for(int j=0;j<64;j++) {
            if(!std::isfinite(b[k][j])) return 2;
            error=std::max(error,std::abs(b[k][j]-c[k][j]));
            peak=std::max(peak,std::abs(b[k][j]));
        }
    }
    printf("LowEnd Boost Extended graph peak %.9g error %.9g\n",peak,error);
    return error<=1e-5f && peak>1.f ? 0 : 3;
}
''', encoding="utf-8")
        exe = out / "boost.exe"
        subprocess.run(["g++", "-std=c++17", "-O2", "-ffp-contract=off", "-I", ROOT / "experiments/qt-faust/portable",
                        "-I", out, "-I", tools["include"], cpp, "-o", exe], check=True, timeout=120)
        subprocess.run([exe], check=True, timeout=30)


if __name__ == "__main__":
    main(*sys.argv[1:])
