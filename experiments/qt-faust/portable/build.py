from pathlib import Path
import spectral_fft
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
from compile_options import faust_libraries, new_record, record_generated, run_native, write_record, model_options, validate_model_compilation
import midi_device
import file_codec
import link_sources

src = Path(__file__).resolve().parent
qt = Path(os.environ["QT_ROOT_DIR"])
tools = json.loads(Path("win-bench/tools.json").read_text(encoding="utf-8"))
out = Path("Mix")
out.mkdir()
event = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text(encoding="utf-8"))
# A reusable workflow receives the caller’s event, not its per-job matrix inputs.
library = os.environ.get("LIBRARY_MODEL")
inputs = {"library": library} if library else (event.get("inputs") or {})
benchmark_requested = inputs.get("request") in ('stages', 'generic')
benchmark_audio = os.environ.get("BENCHMARK_AUDIO") == "true"
if benchmark_requested and benchmark_audio:
    raise ValueError("Choisir le banc historique ou la mesure de la console, pas les deux")
profile_path = os.environ.get("SCMIXER_COMPILE_OPTIONS")
profile = model_options(profile_path, inputs.get("model", "")) if profile_path else None
graph = prepare_model(inputs, out, benchmark_requested)
layout = json.loads((out/"model.json").read_text(encoding="utf-8"))["layout"]
has_files = any(d["name"].startswith(("scmixer.file-player.","scmixer.file-source.")) for d in graph["defs"])
has_link = any(d["name"].startswith("scmixer.file-source.") for d in graph["defs"])
if has_files and benchmark_audio:
    raise ValueError("La mesure du lecteur exige un fichier de référence explicite ; aucun PCM n’est chargé par le banc synthétique")
record = new_record(out/"model.json", "windows-x64", tools["faust"], "g++", Path("fc"))
record["engine"] = "Faust"
record["scope"] = "faust-and-native-console"
if profile:
    record["selectedProfile"] = {"target": "windows-x64-fma", "candidate": profile["candidate"],
                                 "profileSha256": hashlib.sha256(Path(profile_path).read_bytes()).hexdigest(),
                                 "faustOptions": profile["faustOptions"], "cxxFlags": profile["cxxFlags"]}
# Seen as a MIDI device by the other programs: a program of its own, beside the console.
presented = bool(layout.get("interface", {}).get("control", {}).get("device"))
if presented:
    midi_device.build(src/"midi"/"device.cpp", Path("win-bench/midi").resolve(), out.resolve()/"midi")
if not benchmark_requested:
    graph = narrow(graph)
# Every SynthDef of the graph, built by sclang with the mxPortable metadata, translated by FaustCollision.
work = Path("win-bench/portable").resolve()
plan = prepare_faust(work, prepare_dsps(graph["defs"], work, tools["sclang"], Path("fc").resolve()))
if profile:
    validate_model_compilation(profile, record, plan)
controls = compile_dsps(graph["defs"], plan, out.resolve(), tools["faust"], tools["lib"],
                        vectorize=not benchmark_requested, record=record,
                        faust_options=profile["faustOptions"] if profile else ())
write_graph_data(graph, controls, out, probe_points(graph, layout))
if has_link:
    sheet=sp.check_output(["node","--input-type=module","-e",
        "import {filePlayerSheet} from './engine/src/contract/file-player.js'; process.stdout.write(JSON.stringify(filePlayerSheet));"])
    with (out/"Model.h").open("a",encoding="utf-8") as model_header:
        model_header.write(f'inline constexpr char filePlayerSheetHex[]="{sheet.hex()}";\n')
record_generated(record, [out/"Model.h", out/"GraphData.h", out/"Dsps.h", *sorted(out.glob("d*.hpp"))])
if profile and profile["generated"] != {name: digest for name, digest in record["generated"].items() if name != "Model.h"}:
    raise ValueError("Sources C++ générées différentes de celles mesurées")
faust_sources = work / "build/faust"
record["faustLibraries"] = faust_libraries(faust_sources)
exe = stamp(out)
def run(*args, **kwargs):
    print(*args,flush=True)
    sp.run(args,check=True,timeout=600,**kwargs)

link_flags=[]
if has_link:
    dependencies=json.loads(Path(os.environ["SCMIXER_LINK_SOURCES"]).read_text(encoding="utf-8")) if "SCMIXER_LINK_SOURCES" in os.environ else link_sources.prepare(Path("win-bench/link-file-sources"))
    link_flags=link_sources.flags(dependencies,Path("win-bench/link-file-requirements"))
    record["linkFileReader"]={"dependencies":dependencies,"timestamp":"host-render-time","phaseLock":False,"automaticGrid":False}
flags=["g++","-std=c++17","-O3","-ffp-contract=off","-DNOMINMAX","-D_USE_MATH_DEFINES",*link_flags]
targets = [("fma", ["-mfma"]), ("avx2", ["-mfma", "-mavx2", "-mprefer-vector-width=256"]),
           ("x64", ["-march=x86-64"])]
if profile:
    targets = [("fma", [])]
for target, cpu in targets:
    native_flags = ["g++", *profile["cxxFlags"], "-DNOMINMAX", "-D_USE_MATH_DEFINES",*link_flags] if profile else [*flags, *cpu]
    run_native(record, run, [*native_flags,"-shared","-I",out,"-I",src,"-I",tools["include"],src/"Audio.cpp",*spectral_fft.flags(out),*(["-lws2_32","-liphlpapi","-lavrt","-lwinmm"] if has_link else []),"-o",out/f"mix-{target}.dll"], target)
wasapi = Path("win-bench/build/wasapi")
run("cmake", "-S", src/"wasapi", "-B", wasapi, "-G", "MinGW Makefiles", "-DCMAKE_BUILD_TYPE=Release")
run("cmake", "--build", wasapi, "--target", "portaudio_static", "--parallel", "2")
pa_inc = wasapi/"_deps/portaudio-src/include"
pa_lib = next(wasapi.rglob("libportaudio.a"))
inc=qt/"include"
codec=file_codec.prepare(Path("win-bench/file-codec")) if has_files else None
sndfile_include=Path(codec["root"])/"include" if codec else Path(tools["lib"])/"android/app/lib/libsndfile/include"
file_flags=[str(Path(codec["root"])/"bin/sndfile.dll")] if codec else []
record["fileReader"]={"pcmType":"double", "pcmBytesPerSample":8,
    "soundfileHeaderSha256":hashlib.sha256((Path(tools["include"])/"faust/gui/Soundfile.h").read_bytes()).hexdigest(),
    "sndfileHeaderSha256":hashlib.sha256((sndfile_include/"sndfile.h").read_bytes()).hexdigest()}
faust_midi = Path(tools["include"])/"faust"/"midi"
rtmidi = faust_midi/"RtMidi.cpp"
record["controllerSources"] = {name: hashlib.sha256((faust_midi/name).read_bytes()).hexdigest()
                               for name in ("RtMidi.cpp", "RtMidi.h", "midi.h")}
run_native(record, run, [*flags,*(["-DSCMIXER_CPU_FMA_ONLY"] if profile else []),"-D__WINDOWS_MM__","-DUNICODE","-D_UNICODE","-I",tools["include"],"-I",sndfile_include,"-I",out,"-I",src,"-I",pa_inc,"-mwindows","-I",inc,"-I",inc/"QtCore","-I",inc/"QtGui","-I",inc/"QtWidgets","-I",inc/"QtNetwork","-I",inc/"QtWebSockets",
    src/"Mix.cpp",rtmidi,"version.o",*file_flags,"-L",qt/"lib","-lQt6WebSockets","-lQt6Network","-lQt6Widgets","-lQt6Gui","-lQt6Core",pa_lib,"-lole32","-luuid","-lwinmm",*(["-lws2_32","-liphlpapi","-lavrt"] if has_link else []),"-o",exe], "standalone")
run("windeployqt","--release","--no-translations","--compiler-runtime",exe)
for name in ["libgcc_s_seh-1.dll","libstdc++-6.dll","libwinpthread-1.dll"]:
    shutil.copy2(shutil.which(name) or Path(shutil.which("g++")).parent/name,out)
shutil.copy2("fc/LICENSE",out/"GPL-3.txt")
shutil.copy2(wasapi/"_deps/portaudio-src/LICENSE.txt",out/"PortAudio-LICENSE.txt")
# Kernel .dsp files are archived once below with the other compiler inputs.
shutil.copytree(src.parent, out/"sources", ignore=shutil.ignore_patterns("__pycache__", "spectral"))
if "dAcid.hpp" in record["generated"]:
    shutil.copy2(spectral_fft.ARCHIVE, out/"sources")
    record["fftw"] = {"url": spectral_fft.URL, "sha256": spectral_fft.SHA256}
    spectral = out/"sources"/"portable"/"spectral"
    shutil.copytree(src/"spectral", spectral, ignore=shutil.ignore_patterns("*.dsp"))
    record["spectralSources"] = {path.relative_to(spectral).as_posix(): hashlib.sha256(path.read_bytes()).hexdigest()
                                 for path in sorted(spectral.rglob("*")) if path.is_file()}
if has_link:
    for name,spec in dependencies.items():
        destination=out/"sources"/"link-file"/name
        if name=="timox":
            destination.mkdir(parents=True)
            for path in ("link-audio/audio.h","link-audio/REFERENCES.md","LICENSE","vendor/nlohmann"):
                origin=Path(spec["root"])/path;target=destination/path;target.parent.mkdir(parents=True,exist_ok=True)
                if origin.is_dir():shutil.copytree(origin,target)
                else:shutil.copy2(origin,target)
        else:shutil.copytree(spec["root"],destination,ignore=shutil.ignore_patterns(".git"))
    shutil.copy2(src/"link-file-dependencies.json",out/"sources"/"link-file")
if codec:
    record["fileReader"]["codec"]=file_codec.package(codec,out)
info = json.loads((out/"build.json").read_bytes())
info["compileOptionsSha256"] = write_record(record, out/"compile-options.json")
if has_link:
    info["linkPlayer"]={"version":1,"files":{file.name:hashlib.sha256(file.read_bytes()).hexdigest()
        for file in [exe,*[out/f"mix-{target}.dll" for target,_ in targets]]}}
(out/"build.json").write_text(json.dumps(info, indent=2), encoding="utf-8")
guide = (src/"README.md").read_text(encoding="utf-8")
(out/"Lisez-moi.md").write_text(guide.replace("{{modelName}}", info["modelName"]).replace("{{executable}}", exe.name), encoding="utf-8")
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
    # Host contracts are independent of CPU dispatch; exercise them once on the reference model.
    host_tests = ["--test-controllers", "--test-asio-capacity"] if cpu_profile == checks[0][0] and not (inputs.get("model") or library or benchmark_requested) else []
    link_tests = ["--test-link-file"] if has_link and cpu_profile == checks[0][0] else []
    report = out/"audio-test.txt"
    try:
        run(exe.resolve(),"--test",*verify,*benchmark_args,*option,*host_tests,*link_tests,env=env,cwd=out)
    finally:
        if verify and report.is_file():
            print(report.read_text(encoding="utf-8"), flush=True)
            report.replace(out/f"audio-{cpu_profile.lower()}.txt")
    if link_tests:
        proof=json.loads((out/"link-player-test.json").read_text(encoding="utf-8"))
        if proof.get("format")!="scmixer.link-player-test.v1" or proof.get("passed") is not True:
            raise ValueError("Qualification du lecteur Link non exécutée ou en échec")
        print("Link player integration:",json.dumps(proof),flush=True)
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
                   '-I',tools['include'],src/'Headless.cpp',*spectral_fft.flags(folder),'-o',target+'.exe']
        run(*command)
        commands[target] = [str(arg) for arg in command]
    benchmark(tools,graph,out,20 if generic else 12,commands)

