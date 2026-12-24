from pathlib import Path
import subprocess as sp
import shutil
import os
import json
import sys
from bench_model import prepare_model
from portable_defs import generate_dsps
from graph_data import write_graph_data
from version import stamp

src = Path(__file__).resolve().parent
qt = Path(os.environ["QT_ROOT_DIR"])
tools = json.loads(Path("win-bench/tools.json").read_text(encoding="utf-8"))
out = Path("Mixxx")
out.mkdir()
event = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text(encoding="utf-8"))
inputs = event.get("inputs", {})
benchmark_requested = inputs.get("request") in ('stages', 'generic')
graph = prepare_model(inputs, out, benchmark_requested)
# Every SynthDef of the graph, built by sclang with the mxPortable metadata, translated by FaustCollision.
controls = generate_dsps(graph["defs"], Path("win-bench/portable").resolve(), out.resolve(), tools["sclang"],
                         tools["faust"], tools["lib"], Path("fc").resolve())
write_graph_data(graph, controls, out)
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
    src/"Mixxx.cpp","version.o","-L",qt/"lib","-lQt6WebSockets","-lQt6Network","-lQt6Widgets","-lQt6Gui","-lQt6Core",pa_lib,"-lole32","-luuid","-lwinmm","-o",exe)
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
    base = Path("baseline").resolve()
    shutil.copytree(out/"sources", base)
    import portable_defs
    for name, count in (("d0", 4), ("d1", 2)):
        assert (base/(name+".hpp")).read_text().count("auto mxPair") == count
    portable_defs.compile_faust(Path("win-bench/portable").resolve(), ["d0", "d1"],
                                tools["faust"], tools["lib"], base, vectorize=False)
    shutil.copyfile(src/"ReferenceNativeBiquad.h", base/"NativeBiquad.h")
    generic = inputs["request"] == "generic"
    run(sys.executable,src/"timed.py")
    targets = [('baseline',base,[]),('optimized',out/'sources',[])]
    if not generic:
        targets += [('avxold',base,['-mavx2','-mprefer-vector-width=256']),('avx2',out/'sources',['-mavx2','-mprefer-vector-width=256'])]
    for target,folder,opts in targets:
        for profile in [False,True]:
            run(*flags,'-march=x86-64' if generic else '-mfma',*opts, *(['-DPROFILE'] if profile else []),'-I',folder,'-I',src,'-I','.', '-I',tools['include'],src/'Headless.cpp','-o',target+('_profile' if profile else '')+'.exe')
    benchmark(exe,tools,graph,out,env,20 if generic else 12)

if inputs.get("request") == "channels":
    import portable_defs, numpy as np, time
    base = Path("scalar").resolve()
    optimized = out/"sources"
    shutil.copytree(optimized, base)
    names = [p.stem for p in optimized.glob("d*.hpp") if "auto mxPair" in p.read_text(encoding="utf-8")]
    print("SIMD pairs", {n:(optimized/(n+".hpp")).read_text(encoding="utf-8").count("auto mxPair") for n in names})
    if names:
        portable_defs.compile_faust(Path("win-bench/portable").resolve(), names,
                                    tools["faust"], tools["lib"], base, vectorize=False)
    shutil.copyfile(src/"ReferenceNativeBiquad.h", base/"NativeBiquad.h")
    for tag, folder in (("before",base),("after",optimized)):
        run(*flags,"-mfma","-I",folder,"-I",src,"-I",tools["include"],src/"Alternate.cpp","-o",tag+".exe")
    for mode in ([], ["motion"]):
        reference = None
        for n in range(7):
            for tag in ["before","after"][::(-1)**n]:
                start = time.perf_counter()
                commands = int(sp.check_output([Path(tag+".exe").resolve(),*mode],timeout=45))
                elapsed = time.perf_counter()-start
                data = Path("alt.raw").read_bytes()
                x = np.frombuffer(data,"<f4")
                assert np.isfinite(x).all() and np.abs(x).max() > .001
                if reference is None:
                    reference = data
                assert reference == data
                if mode:
                    assert commands > 0 and data != fixed
                else:
                    fixed = data
                print("ALTERNATE",tag,n,commands,elapsed,float(np.abs(x).max()),flush=True)
