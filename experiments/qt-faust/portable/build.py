from pathlib import Path
import subprocess as sp
import shutil
import os
import json
import sys
from bench_model import prepare_model
from portable_defs import generate_dsps
from graph_data import write_graph_data
from profile_data import probe_points
from lean import narrow
from version import stamp
from sc_plan import write_plan, embed
import midi_device

src = Path(__file__).resolve().parent
qt = Path(os.environ["QT_ROOT_DIR"])
tools = json.loads(Path("win-bench/tools.json").read_text(encoding="utf-8"))
out = Path("Mix")
out.mkdir()
event = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text(encoding="utf-8"))
# A reusable workflow receives the caller’s event, not its per-job matrix inputs.
library = os.environ.get("LIBRARY_MODEL")
inputs = {"library": library} if library else event.get("inputs", {})
benchmark_requested = inputs.get("request") in ('stages', 'generic')
graph = prepare_model(inputs, out, benchmark_requested)
layout = json.loads((out/"model.json").read_text(encoding="utf-8"))["layout"]
# MIDI or OSC in the base of the maquette: SuperCollider plays, embedded with the graph and its SynthDefs.
# A source that is an audio file too: SuperCollider reads it, as in SCMixer.
controlled = (bool(layout.get("interface", {}).get("control", {}).get("engines"))
              or any("file" in lane for lane in graph["lanes"]))
player = out.resolve()/"supercollider"/"portable"
if controlled:
    embed(Path(tools["sclang"]).parent, player.parent)
    (player/"defs").mkdir(parents=True)
    shutil.copy2(src/"scengine"/"player.scd", player)
# Seen as a MIDI device by the other programs: a program of its own, beside the console.
presented = bool(layout.get("interface", {}).get("control", {}).get("device"))
if presented:
    midi_device.build(src/"midi"/"device.cpp", Path("win-bench/midi").resolve(), out.resolve()/"midi")
if not benchmark_requested:
    graph = narrow(graph)
# Every SynthDef of the graph, built by sclang with the mxPortable metadata, translated by FaustCollision.
controls = generate_dsps(graph["defs"], Path("win-bench/portable").resolve(), out.resolve(), tools["sclang"],
                         tools["faust"], tools["lib"], Path("fc").resolve(), vectorize=not benchmark_requested,
                         played=player/"defs" if controlled else None,
                         widths=[lane["width"] for lane in graph["lanes"]])
write_graph_data(graph, controls, out, probe_points(graph, layout))
if controlled:
    write_plan(graph, controls, player/"plan.scd", probe_points(graph, layout))
exe = stamp(out)
def run(*args, **kwargs):
    print(*args,flush=True)
    sp.run(args,check=True,timeout=600,**kwargs)

flags=["g++","-std=c++17","-O3","-ffp-contract=off","-DNOMINMAX","-D_USE_MATH_DEFINES"]
for target,cpu in [("fma",["-mfma"]), ("avx2",["-mfma","-mavx2","-mprefer-vector-width=256"]),
                   ("x64",["-march=x86-64"])]:
    run(*flags,*cpu,"-shared","-I",out,"-I",src,"-I",tools["include"],src/"Audio.cpp","-o",out/f"mix-{target}.dll")
# Routing of the executor (copies, sums, A/B selection, bus with channel map, mute) on a graph without SynthDef.
run(sys.executable, src/"test_graph.py", tools["include"])
run(sys.executable, src/"test_native_biquads.py")
wasapi = Path("win-bench/build/wasapi")
run("cmake", "-S", src/"wasapi", "-B", wasapi, "-G", "MinGW Makefiles", "-DCMAKE_BUILD_TYPE=Release")
run("cmake", "--build", wasapi, "--target", "portaudio_static", "--parallel", "2")
pa_inc = wasapi/"_deps/portaudio-src/include"
pa_lib = next(wasapi.rglob("libportaudio.a"))
inc=qt/"include"
run(*flags,"-I",out,"-I",src,"-I",pa_inc,"-mwindows","-I",inc,"-I",inc/"QtCore","-I",inc/"QtGui","-I",inc/"QtWidgets","-I",inc/"QtNetwork","-I",inc/"QtWebSockets",
    src/"Mix.cpp","version.o","-L",qt/"lib","-lQt6WebSockets","-lQt6Network","-lQt6Widgets","-lQt6Gui","-lQt6Core",pa_lib,"-lole32","-luuid","-lwinmm","-o",exe)
run("windeployqt","--release","--no-translations","--compiler-runtime",exe)
for name in ["libgcc_s_seh-1.dll","libstdc++-6.dll","libwinpthread-1.dll"]:
    shutil.copy2(shutil.which(name) or Path(shutil.which("g++")).parent/name,out)
env=dict(os.environ,PATH=r"C:\Windows\System32;C:\Windows",QT_QPA_PLATFORM="windows")
verify = ["--verify-audio"] if os.environ.get("VERIFY_AUDIO") == "true" else []
for option in [["--avx2"],["--generic"],[]]:
    report = Path("audio-test.txt")
    if verify:
        report.unlink(missing_ok=True)
    try:
        run(exe.resolve(),"--test",*verify,*option,env=env)
    finally:
        if verify and report.is_file():
            print(report.read_text(encoding="utf-8"), flush=True)
            shutil.copy2(report, out/("audio-avx2.txt" if "--avx2" in option else "audio-x64.txt" if option else "audio-native.txt"))
if controlled:
    # The embedded SuperCollider reads the player and the plan without a driver. Its messages explain a failure.
    try:
        run(exe.resolve(),"--test","--engine",env=env)
    finally:
        for file in (Path("engine-test.txt"), Path(os.environ["LOCALAPPDATA"])/"SCMixer/Mix/test.log"):
            if file.is_file():
                print("\n".join(file.read_text(encoding="utf-8").splitlines()[-120:]), flush=True)
if presented:
    try:
        run(exe.resolve(),"--test","--midi-device",env=env)
    finally:
        if Path("device-test.txt").is_file():
            print(Path("device-test.txt").read_text(encoding="utf-8"), flush=True)
shutil.copy2("fc/LICENSE",out/"GPL-3.txt")
shutil.copy2(wasapi/"_deps/portaudio-src/LICENSE.txt",out/"PortAudio-LICENSE.txt")
info = json.loads((out/"build.json").read_bytes())
guide = (src/"README.md").read_text(encoding="utf-8")
(out/"Lisez-moi.md").write_text(guide.replace("{{modelName}}", info["modelName"]).replace("{{executable}}", exe.name), encoding="utf-8")
shutil.copytree(src.parent,out/"sources",ignore=shutil.ignore_patterns("__pycache__"))
shutil.copy2("engine/src/contract/sc-dsp.json",out/"sources")
shutil.copytree("engine/sc",out/"sources"/"engine-sc")
shutil.copy2("engine/src/contract/portable-eq.json",out/"sources")
for name in ["Model.h", "GraphData.h", "Dsps.h"]:
    shutil.move(out/name, out/"sources"/name)
for file in out.glob("d*.hpp"):
    shutil.move(file, out/"sources"/file.name)
shutil.copy2("console.png",out)
shutil.copy2(".github/workflows/portable.yml",out/"sources")
for name in ["Qt6Core","Qt6Gui","Qt6Widgets"]:
    if not (out/(name+".dll")).exists():
        raise RuntimeError(f"Missing {name}")


if benchmark_requested:
    from bench import benchmark
    import portable_defs, native_biquads
    base = Path("baseline").resolve()
    shutil.copytree(out/"sources", base)
    assert (base/"d0.hpp").read_text().count("mxbiquad::Section") == 8
    native_biquads.share_eq_branches = lambda source: source
    work = Path("win-bench/portable").resolve()
    portable_defs.compile_faust(work, {"d0": portable_defs.defaults(work, "d0")}, tools["faust"], tools["lib"], base, vectorize=False)
    assert (base/"d0.hpp").read_text().count("mxbiquad::Section") == 14
    generic = inputs["request"] == "generic"
    targets = [('baseline',base,['-DPREVIOUS_GRAPH']), ('dj',out/'sources',['-DPREVIOUS_GRAPH']), ('graph',out/'sources',[])]
    if not generic:
        targets.append(('avx2',out/'sources',['-mavx2','-mprefer-vector-width=256']))
    for target,folder,opts in targets:
        run(*flags,'-march=x86-64' if generic else '-mfma',*opts,'-I',folder,'-I',src,'-I',tools['include'],src/'Headless.cpp','-o',target+'.exe')
    benchmark(exe,tools,graph,out,env,20 if generic else 12)
