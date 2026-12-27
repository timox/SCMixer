from pathlib import Path
import subprocess as sp
import shutil
import os
import json
import hashlib
from bench_model import prepare_model
from portable_defs import prepare_dsps, prepare_faust, compile_dsps
from graph_data import write_graph_data
from profile_data import probe_points
from lean import narrow
from version import stamp
from compile_options import new_record, record_generated, run_native, write_record, model_options, validate_model_compilation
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
benchmark_audio = os.environ.get("BENCHMARK_AUDIO") == "true"
if benchmark_requested and benchmark_audio:
    raise ValueError("Choisir le banc historique ou la mesure de la console, pas les deux")
profile_path = os.environ.get("SCMIXER_COMPILE_OPTIONS")
profile = model_options(profile_path, inputs.get("model", "")) if profile_path else None
graph = prepare_model(inputs, out, benchmark_requested)
layout = json.loads((out/"model.json").read_text(encoding="utf-8"))["layout"]
# Audio-file sources still use their existing reader. Controller I/O does not select audio execution.
controlled = any("file" in lane for lane in graph["lanes"])
if controlled and (benchmark_requested or benchmark_audio or profile):
    raise ValueError("Mesure Faust impossible : ce modèle est actuellement exécuté par SuperCollider")
record = new_record(out/"model.json", "windows-x64", tools["faust"], "g++", Path("fc"))
record["engine"] = "SuperCollider" if controlled else "Faust"
record["scope"] = "faust-and-native-console"
if profile:
    record["selectedProfile"] = {"target": "windows-x64-fma", "candidate": profile["candidate"],
                                 "profileSha256": hashlib.sha256(Path(profile_path).read_bytes()).hexdigest(),
                                 "faustOptions": profile["faustOptions"], "cxxFlags": profile["cxxFlags"]}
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
work = Path("win-bench/portable").resolve()
plan = prepare_faust(work, prepare_dsps(graph["defs"], work, tools["sclang"], Path("fc").resolve(),
                                         played=player/"defs" if controlled else None,
                                         widths=[lane["width"] for lane in graph["lanes"]]))
if profile:
    validate_model_compilation(profile, record, plan)
controls = compile_dsps(graph["defs"], plan, out.resolve(), tools["faust"], tools["lib"],
                        vectorize=not benchmark_requested, record=record,
                        faust_options=profile["faustOptions"] if profile else ())
write_graph_data(graph, controls, out, probe_points(graph, layout))
record_generated(record, [out/"Model.h", out/"GraphData.h", out/"Dsps.h", *sorted(out.glob("d*.hpp"))])
if profile and profile["generated"] != {name: digest for name, digest in record["generated"].items() if name != "Model.h"}:
    raise ValueError("Sources C++ générées différentes de celles mesurées")
faust_sources = Path("win-bench/portable/build/faust").resolve()
record["faustLibraries"] = {name: hashlib.sha256((faust_sources/name).read_bytes()).hexdigest()
                            for name in ("sc.lib", "sctables.lib")}
if controlled:
    write_plan(graph, controls, player/"plan.scd", probe_points(graph, layout))
exe = stamp(out)
def run(*args, **kwargs):
    print(*args,flush=True)
    sp.run(args,check=True,timeout=600,**kwargs)

flags=["g++","-std=c++17","-O3","-ffp-contract=off","-DNOMINMAX","-D_USE_MATH_DEFINES"]
targets = [("fma", ["-mfma"]), ("avx2", ["-mfma", "-mavx2", "-mprefer-vector-width=256"]),
           ("x64", ["-march=x86-64"])]
if profile:
    targets = [("fma", [])]
for target, cpu in targets:
    native_flags = ["g++", *profile["cxxFlags"], "-DNOMINMAX", "-D_USE_MATH_DEFINES"] if profile else [*flags, *cpu]
    run_native(record, run, [*native_flags,"-shared","-I",out,"-I",src,"-I",tools["include"],src/"Audio.cpp","-o",out/f"mix-{target}.dll"], target)
wasapi = Path("win-bench/build/wasapi")
run("cmake", "-S", src/"wasapi", "-B", wasapi, "-G", "MinGW Makefiles", "-DCMAKE_BUILD_TYPE=Release")
run("cmake", "--build", wasapi, "--target", "portaudio_static", "--parallel", "2")
pa_inc = wasapi/"_deps/portaudio-src/include"
pa_lib = next(wasapi.rglob("libportaudio.a"))
inc=qt/"include"
faust_midi = Path(tools["include"])/"faust"/"midi"
rtmidi = faust_midi/"RtMidi.cpp"
record["controllerSources"] = {name: hashlib.sha256((faust_midi/name).read_bytes()).hexdigest()
                               for name in ("RtMidi.cpp", "RtMidi.h", "midi.h")}
run_native(record, run, [*flags,*(["-DSCMIXER_CPU_FMA_ONLY"] if profile else []),"-D__WINDOWS_MM__","-DUNICODE","-D_UNICODE","-I",tools["include"],"-I",out,"-I",src,"-I",pa_inc,"-mwindows","-I",inc,"-I",inc/"QtCore","-I",inc/"QtGui","-I",inc/"QtWidgets","-I",inc/"QtNetwork","-I",inc/"QtWebSockets",
    src/"Mix.cpp",rtmidi,"version.o","-L",qt/"lib","-lQt6WebSockets","-lQt6Network","-lQt6Widgets","-lQt6Gui","-lQt6Core",pa_lib,"-lole32","-luuid","-lwinmm","-o",exe], "standalone")
run("windeployqt","--release","--no-translations","--compiler-runtime",exe)
for name in ["libgcc_s_seh-1.dll","libstdc++-6.dll","libwinpthread-1.dll"]:
    shutil.copy2(shutil.which(name) or Path(shutil.which("g++")).parent/name,out)
shutil.copy2("fc/LICENSE",out/"GPL-3.txt")
shutil.copy2(wasapi/"_deps/portaudio-src/LICENSE.txt",out/"PortAudio-LICENSE.txt")
info = json.loads((out/"build.json").read_bytes())
info["compileOptionsSha256"] = write_record(record, out/"compile-options.json")
(out/"build.json").write_text(json.dumps(info, indent=2), encoding="utf-8")
guide = (src/"README.md").read_text(encoding="utf-8")
(out/"Lisez-moi.md").write_text(guide.replace("{{modelName}}", info["modelName"]).replace("{{executable}}", exe.name), encoding="utf-8")
shutil.copytree(src.parent,out/"sources",ignore=shutil.ignore_patterns("__pycache__"))
# Preserve only the sources actually passed to Faust and the local translator libraries.
# These are build sources for reproducibility, not a runtime cache.
source_bundle = out/"sources"/"faust"
source_bundle.mkdir()
# Preserve the exact Faust MIDI implementation compiled into the standalone (license notices included).
(source_bundle/"midi").mkdir()
for name in ("RtMidi.cpp", "RtMidi.h", "midi.h"):
    shutil.copy2(faust_midi/name, source_bundle/"midi"/name)
for entry in record["faust"]:
    shutil.copy2(Path(entry["cwd"])/entry["source"], source_bundle/entry["source"])
for name in record["faustLibraries"]:
    shutil.copy2(faust_sources/name, source_bundle/name)
shutil.copy2("engine/src/contract/sc-dsp.json",out/"sources")
shutil.copytree("engine/sc",out/"sources"/"engine-sc")
shutil.copy2("engine/src/contract/portable-eq.json",out/"sources")
for name in ["Model.h", "GraphData.h", "Dsps.h"]:
    shutil.move(out/name, out/"sources"/name)
for file in out.glob("d*.hpp"):
    shutil.move(file, out/"sources"/file.name)
shutil.copy2(".github/workflows/portable.yml",out/"sources")


# One launch per compiled CPU target, in the assembled package without the build toolchain.
env=dict(os.environ,PATH=r"C:\Windows\System32;C:\Windows",QT_QPA_PLATFORM="windows")
env.pop("QT_PLUGIN_PATH", None)
env.pop("QT_QPA_PLATFORM_PLUGIN_PATH", None)
verify = ["--verify-audio"] if os.environ.get("VERIFY_AUDIO") == "true" or benchmark_audio else []
benchmark_args = ["--benchmark-audio"] if benchmark_audio else []
# Explicit CPU selection for benchmark: a missing CPU feature is an error, never a different profile.
checks = [("FMA", ["--fma"])] if profile else [
    ("AVX2", ["--avx2"]), ("x64", ["--generic"]),
    ("FMA", ["--fma"]) if benchmark_audio else ("native", [])]
for cpu_profile, option in checks:
    # The controller contract is independent of CPU dispatch; exercise it once on the reference model.
    controller_test = ["--test-controllers"] if cpu_profile == checks[0][0] and not (inputs.get("model") or library or benchmark_requested or benchmark_audio) else []
    report = out/"audio-test.txt"
    try:
        run(exe.resolve(),"--test",*verify,*benchmark_args,*option,*controller_test,env=env,cwd=out)
    finally:
        if verify and report.is_file():
            print(report.read_text(encoding="utf-8"), flush=True)
            report.replace(out/f"audio-{cpu_profile.lower()}.txt")
    if verify and not (out/f"audio-{cpu_profile.lower()}.txt").is_file():
        raise ValueError(f"Rapport de vérification audio absent : {cpu_profile}")
    if benchmark_audio:
        report = out/"benchmark-audio.json"
        result = json.loads(report.read_bytes())
        if (result["cpuProfile"] != cpu_profile or result["modelSha256"] != info["modelSha256"]
                or result["compileOptionsSha256"] != info["compileOptionsSha256"]
                or result["audioSha256"] != hashlib.sha256((out/f"mix-{cpu_profile.lower()}.dll").read_bytes()).hexdigest()):
            raise ValueError("Mesure audio incohérente avec le modèle, le binaire ou le profil CPU demandé")
        if result["engine"] != "Faust" or result["scope"] != "synthetic-audio-process" or not result["scenarios"]:
            raise ValueError("Rapport de mesure audio incomplet")
        for scenario in result["scenarios"]:
            if len(scenario["blockTimesNs"]) != scenario["blocks"]:
                raise ValueError(f"Mesures brutes incomplètes : {cpu_profile}/{scenario['scenario']}")
        report.replace(out/f"benchmark-audio-{cpu_profile.lower()}.json")
if controlled:
    # The embedded SuperCollider reads the player and the plan without a driver. Its messages explain a failure.
    try:
        run(exe.resolve(),"--test","--engine",env=env,cwd=out)
    finally:
        report = out/"engine-test.txt"
        for file in (report, Path(os.environ["LOCALAPPDATA"])/"SCMixer/Mix/test.log"):
            if file.is_file():
                print("\n".join(file.read_text(encoding="utf-8").splitlines()[-120:]), flush=True)
        if report.is_file():
            report.replace(report.name)
if presented:
    try:
        run(exe.resolve(),"--test","--midi-device",env=env,cwd=out)
    finally:
        report = out/"device-test.txt"
        if report.is_file():
            print(report.read_text(encoding="utf-8"), flush=True)
            report.replace(report.name)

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
    commands = {}
    for target,folder,opts in targets:
        command = [*flags,'-march=x86-64' if generic else '-mfma',*opts,'-I',folder,'-I',src,
                   '-I',tools['include'],src/'Headless.cpp','-o',target+'.exe']
        run(*command)
        commands[target] = [str(arg) for arg in command]
    benchmark(tools,graph,out,20 if generic else 12,commands)

