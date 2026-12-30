"""Build and run test_graph.cpp on a graph without SynthDef: the routing of Graph.h, independent of Faust."""
from copy import deepcopy
import math
import subprocess
import sys
import tempfile
from pathlib import Path

from graph_data import write_graph_data

HERE = Path(__file__).resolve().parent
M = lambda pairs: [{"from": a, "to": b} for a, b in pairs]
GRAPH = {
    "format": "scmixer.graph.v1",
    "order": ["lane-a", "lane-b", "lane-bus", "lane-master", "lane-cue"],
    "defs": [{"name": "mx_mix"}, {"name": "test_gain"}],
    "lanes": [
        dict(id="lane-a", name="A", kind="source", width=2, busCount=0, inputs=[1, 2],
             ops=[dict(kind="input", bus=0, args=dict(mul=1, add=0)),
                  {"kind": "testGain", "bus": 0, "def": 1, "args": dict(gain=2), "bypass": True},
                  {"kind": "mix", "bus": 0, "def": 0, "args": dict(volume=.5, mute=0, controlLag=0)}],
             destinations=[dict(lane="lane-master", levelDb=0, mute=False),
                           dict(lane="lane-bus", levelDb=-6, mute=False, channelMap=M([(2, 1)]))]),
        dict(id="lane-b", name="B", kind="source", width=1, busCount=1, inputs=[3],
             ops=[dict(kind="input", bus=0, args=dict(mul=1, add=0)),
                  dict(kind="laneTap", bus=0, left=1),
                  dict(kind="input", bus=0, args=dict(mul=0, add=0)),
                  dict(kind="laneSelect", bus=0, left=1, args=dict(selectedB=1))],
             destinations=[dict(lane="lane-master", levelDb=0, mute=False, channelMap=M([(1, 2)])),
                           dict(lane="lane-cue", levelDb=0, mute=False)]),
        dict(id="lane-bus", name="Bus", kind="bus", width=2, busCount=1,
             ops=[dict(kind="laneTap", bus=0, left=1),
                  dict(kind="laneSum", bus=0, left=0, right=1, args=dict(leftGain=.5, rightGain=.5)),
                  dict(kind="laneMeter", bus=0, meter="lane-bus")],
             destinations=[dict(lane="lane-master", levelDb=0, mute=False, channelMap=M([(1, 1), (2, 2)]))]),
        dict(id="lane-master", name="Master", kind="output", width=2, busCount=0, ops=[],
             destinations=[dict(physical=1, width=2, levelDb=0, mute=False)]),
        dict(id="lane-cue", name="Cue", kind="output", width=2, busCount=0, ops=[],
             destinations=[dict(physical=3, width=2, levelDb=0, mute=False)]),
    ],
}


def prepare_fixture(out, wide=False):
    """Generate the routing fixture shared by the test and the Meter benchmark."""
    graph = GRAPH
    if wide:
        # Keep the existing output mapping; exercise two additional measured channels.
        graph = deepcopy(GRAPH)
        graph["lanes"][2]["width"] = 4
        graph["lanes"][0]["destinations"][1]["channelMap"] += M([(1, 3), (2, 4)])
        # Neutral circuit ports: no Mix, six independent inputs and outputs.
        graph["lanes"] += [
            dict(id="entry", name="Entrée", kind="source", width=6, busCount=0,
                 inputs=[9, 10, 13, 14, 21, 22],
                 ops=[dict(kind="input", bus=0, args=dict(mul=1, add=0))],
                 destinations=[dict(lane="exit", levelDb=0, mute=False,
                                    channelMap=M([(c, c) for c in range(1, 7)]))]),
            dict(id="exit", name="Sortie", kind="output", width=6, busCount=0, ops=[],
                 destinations=[dict(physical=5, width=6, levelDb=0, mute=False)]),
        ]
        graph["order"] += ["entry", "exit"]
    points = [(0, 0), (0, 2), (2, 2), (2, 256), (3, 256)]
    if wide:
        points.append((1, 0))
    write_graph_data(graph, [{}, {"gain": 2}], out, points)
    write_test_dsps(out)


def write_test_dsps(out, host=False):
    common = (
        "#pragma once\n#include <faust/dsp/dsp.h>\n#include <faust/gui/MapUI.h>\n"
        # Mix without processing: the executor applies its volume.
        "struct MixDef : dsp {\n"
        "int getNumInputs() override { return 2; }\nint getNumOutputs() override { return 2; }\n"
        "void buildUserInterface(UI *) override {}\nint getSampleRate() override { return 48000; }\n"
        "void init(int) override {}\nvoid instanceInit(int) override {}\nvoid instanceConstants(int) override {}\n"
        "void instanceResetUserInterface() override {}\nvoid instanceClear() override {}\n"
        "dsp *clone() override { return new MixDef; }\nvoid metadata(Meta *) override {}\n"
        "void compute(int n, float **in, float **out) override {\n"
        "for (int c = 0; c < 2; ++c) for (int j = 0; j < n; ++j) out[c][j] = in[c][j]; }\n};\n"
    )
    if host:
        definitions = (
            "inline constexpr int defCount = 1;\nstruct KeyProbe : MixDef {\n"
            "int getNumInputs() override { return 4; }\n"
            "void compute(int n, float **in, float **out) override {\n"
            "for (int c = 0; c < 2; ++c) for (int j = 0; j < n; ++j) out[c][j] = in[c+2][j]; }\n};\n"
            "inline dsp *makeDef(int index) { return index == 0 ? new KeyProbe : nullptr; }\n"
            'inline constexpr const char *defControls0[] = {""};\n'
            "inline constexpr const char *const *defControls[] = {defControls0};\n")
    else:
        definitions = (
            # The inserted DSP exposes its advancing state so the test observes frozen state in bypass.
            "inline constexpr int defCount = 2;\nstruct GainDef : MixDef {\n"
            "float gain = 2.f; int position = 0;\n"
            "void buildUserInterface(UI *ui) override { ui->addHorizontalSlider(\"gain\", &gain, 2, 0, 2, .1f); }\n"
            "dsp *clone() override { return new GainDef; }\n"
            "void compute(int n, float **in, float **out) override {\n"
            "for (int j = 0; j < n; ++j) {\n"
            "for (int c = 0; c < 2; ++c) out[c][j] = in[c][j] * gain + position * .001f;\n"
            "position = (position + 1) % 127; } }\n};\n"
            "inline dsp *makeDef(int index) { if (index == 0) return new MixDef; if (index == 1) return new GainDef; return nullptr; }\n"
            'inline constexpr const char *defControls0[] = {""};\n'
            'inline constexpr const char *defControls1[] = {"gain", ""};\n'
            "inline constexpr const char *const *defControls[] = {defControls0, defControls1};\n")

    (out / "Dsps.h").write_text(common + definitions, encoding="utf-8")


def prepare_host_fixture(out, auxiliary):
    """Two five-transit branches, distinct host output, and a test-only key observer."""
    entry, exit = "entry", "exit"
    buses = [f"bus-{i}" for i in range(10)]

    def send(lane, gain=0, mapping=((1, 1), (2, 2))):
        return dict(lane=lane, levelDb=gain, mute=False, channelMap=M(mapping))

    def make(name, kind, destinations, ops=()):
        return dict(id=name, name=name, kind=kind, width=2, busCount=0, ops=list(ops), destinations=destinations)

    lanes = [make(entry, "source", [send(buses[0]), send(buses[1])]), make(exit, "output", [])]
    for i, bus in enumerate(buses):
        destination = send(buses[i + 2]) if i < 8 else (
            send(exit) if i == 8 else send(exit, 20 * math.log10(.5), ((1, 2), (2, 1))))
        ops = [{"kind": "probeKey", "bus": 0, "def": 0}] if auxiliary and i == 1 else []
        lanes.append(make(bus, "bus", [destination], ops))
    host = {"input": dict(lane=entry, width=2), "output": dict(lane=exit, width=2)}
    defs = []
    if auxiliary:
        host["sidechain"] = dict(lane=entry, width=2)
        lanes[0]["ops"].append(dict(kind="sidechain", bus=0, family="sidechain", inserted=True, bypass=False))
        branch = lanes[3]
        branch["busCount"] = 1
        branch["ops"].insert(0, dict(kind="laneTap", bus=0, left=1))
        branch["ops"].append(dict(kind="laneSum", bus=0, left=0, right=1, family="wetDry", inserted=True,
                                  args=dict(wetPct=100), controls=[dict(control="wetPct", label="Wet/Dry",
                                                                        min=0, max=100, unit="%")]))
        defs = [{"name": "test-key", "faust": {"id": "test-key", "modulation": [{"source": "envelope"}]}}]
    graph = {"order": [entry, *buses[::2], *buses[1::2], exit], "lanes": lanes, "host": host, "defs": defs}
    # Only observe the actual auxiliary pointers; this is not a catalogue effect.
    write_test_dsps(out, host=True)
    write_graph_data(graph, [{}] if auxiliary else [], out)


def main(include, compiler="g++"):
    """include: folder holding faust/dsp/dsp.h."""
    with tempfile.TemporaryDirectory() as tmp:
        out = Path(tmp)
        prepare_fixture(out, wide=True)
        exe = out / "test-graph.exe"
        subprocess.run([compiler, "-std=c++17", "-O2", "-I", out, "-I", HERE, "-I", include,
                        HERE / "test_graph.cpp", "-o", exe], check=True, timeout=240)
        subprocess.run([exe], check=True, timeout=60)
        for auxiliary in (False, True):
            prepare_host_fixture(out, auxiliary)
            subprocess.run([compiler, "-std=c++17", "-O2", "-I", out, "-I", HERE, "-I", include,
                            HERE / "test_host_graph.cpp", "-o", exe], check=True, timeout=240)
            subprocess.run([exe], check=True, timeout=60)


if __name__ == "__main__":
    main(*sys.argv[1:])
