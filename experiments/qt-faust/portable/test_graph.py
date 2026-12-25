"""Build and run test_graph.cpp on a graph without SynthDef: the routing of Graph.h, independent of Faust."""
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
    "defs": [],
    "lanes": [
        dict(id="lane-a", name="A", kind="source", width=2, busCount=0, inputs=[1, 2],
             ops=[dict(kind="input", bus=0, args=dict(mul=1, add=0))],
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
                  dict(kind="laneSum", bus=0, left=0, right=1, args=dict(leftGain=.5, rightGain=.5))],
             destinations=[dict(lane="lane-master", levelDb=0, mute=False, channelMap=M([(1, 1), (2, 2)]))]),
        dict(id="lane-master", name="Master", kind="output", width=2, busCount=0, ops=[],
             destinations=[dict(physical=1, width=2, levelDb=0, mute=False)]),
        dict(id="lane-cue", name="Cue", kind="output", width=2, busCount=0, ops=[],
             destinations=[dict(physical=3, width=2, levelDb=0, mute=False)]),
    ],
}


def main(include, compiler="g++"):
    """include: folder holding faust/dsp/dsp.h."""
    with tempfile.TemporaryDirectory() as tmp:
        out = Path(tmp)
        write_graph_data(GRAPH, [], out, [(0, 0), (2, 1)])
        (out / "Dsps.h").write_text(
            "#pragma once\n#include <faust/dsp/dsp.h>\n#include <faust/gui/MapUI.h>\ninline constexpr int defCount = 0;\n"
            "inline dsp *makeDef(int) { return nullptr; }\n"
            'inline constexpr const char *defControls0[] = {""};\n'
            "inline constexpr const char *const *defControls[] = {defControls0};\n", encoding="utf-8")
        exe = out / "test-graph.exe"
        subprocess.run([compiler, "-std=c++17", "-O2", "-I", out, "-I", HERE, "-I", include,
                        HERE / "test_graph.cpp", "-o", exe], check=True, timeout=240)
        subprocess.run([exe], check=True, timeout=60)


if __name__ == "__main__":
    main(*sys.argv[1:])
