from pathlib import Path
import base64
import subprocess as sp
import shutil
import os
import json
from profile_data import DEFAULT, generate
from version import stamp

src = Path(__file__).resolve().parent
qt = Path(os.environ["QT_ROOT_DIR"])
gen = Path("win-bench/build/faust")
out = Path("Mixxx")
out.mkdir()
event = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text(encoding="utf-8")) if os.getenv("GITHUB_EVENT_NAME") == "workflow_dispatch" else {}
inputs = event.get("inputs", {})
profile = inputs.get("model", "")
if os.environ.get("GITHUB_EVENT_NAME") == "pull_request":
    # Qualify the package with the same optional fields an exported maquette supplies.
    fixture_icon = src.parents[2] / "desktop/resources/scmixer.ico"
    compander = [2, 0, 1, 250, 4000] + [1, 0] * 8 + [0, -20, 1, .25, 10, 100, 1, 0, 0] * 3
    profile = json.dumps(dict(
        format="scmixer.mixer.v2", first=[9, 11, 13, 15, 1, 3], strips=[DEFAULT] * 6,
        program=[
            [[1, 1, 1, 1000, .707, 1, .5, .2, 2, 1], [0, 1, 1, 0, 0, 0, 0], compander],
            [compander], [[0, 1, 1, 0, 0, 0, 0], compander], [compander],
        ],
        stripOptions=[[1, 0, 2, 2.24, 0]] * 4 + [[0, 0, 2, 1, 0], [0, 0, 0, 1, 0]],
        stripScales=[1, .5, 1, 1],
        layout={"console": True, "verticalEq": True, "labels": {"presence": "Prés."},
                "studio": {"s0.gain": [0, 0, "vertical", {"size": "large", "color": "#a8d1ff", "font": 14}],
                           "s1.gain": [0, 0, "vertical"], "s0.c0.low.thresholdDb": [1, 0, "dial"]}},
        model={"id": "preset-1", "revision": "1" * 64, "layoutRevision": "2" * 64},
        scmixerVersion="0.2.34", modelName="Mixxx · Qualification",
        icon=base64.b64encode(fixture_icon.read_bytes()).decode("ascii"),
    ))
generate(profile, out, inputs.get("model_name", ""), require_export=bool(profile))
exe = stamp(out)
def run(*args, **kwargs):
    print(*args,flush=True)
    sp.run(args,check=True,timeout=240,**kwargs)

flags=["g++","-std=c++17","-O3","-ffp-contract=off","-DNOMINMAX","-D_USE_MATH_DEFINES"]
for target,cpu in [("fma","-mfma"),("x64","-march=x86-64")]:
    run(*flags,cpu,"-shared","-I",out,"-I",gen,"-I",Path("win-bench/include.txt").read_text(encoding="utf-8"),
        src/"Audio.cpp","-o",out/f"mix-{target}.dll")
multiband_test = Path("test-multiband.exe")
run(*flags, src/"test_multiband.cpp", "-o", multiband_test)
run(multiband_test.resolve())
wasapi = Path("win-bench/build/wasapi")
run("cmake", "-S", src/"wasapi", "-B", wasapi, "-G", "MinGW Makefiles", "-DCMAKE_BUILD_TYPE=Release")
run("cmake", "--build", wasapi, "--target", "portaudio_static", "--parallel", "2")
pa_inc = wasapi/"_deps/portaudio-src/include"
pa_lib = next(wasapi.rglob("libportaudio.a"))
inc=qt/"include"
run(*flags,"-I",out,"-I",pa_inc,"-mwindows","-I",inc,"-I",inc/"QtCore","-I",inc/"QtGui","-I",inc/"QtWidgets","-I",inc/"QtNetwork","-I",inc/"QtWebSockets",
    src/"Mixxx.cpp","version.o","-L",qt/"lib","-lQt6WebSockets","-lQt6Network","-lQt6Widgets","-lQt6Gui","-lQt6Core",pa_lib,"-lole32","-luuid","-lwinmm","-o",exe)
run("windeployqt","--release","--no-translations","--compiler-runtime",exe)
for name in ["libgcc_s_seh-1.dll","libstdc++-6.dll","libwinpthread-1.dll"]:
    shutil.copy2(shutil.which(name) or Path(shutil.which("g++")).parent/name,out)
env=dict(os.environ,PATH=r"C:\Windows\System32;C:\Windows",QT_QPA_PLATFORM="windows")
for option in [[],["--generic"]]:
    run(exe.resolve(),"--test",*option,env=env)
shutil.copy2("fc/LICENSE",out/"GPL-3.txt")
shutil.copy2(wasapi/"_deps/portaudio-src/LICENSE.txt",out/"PortAudio-LICENSE.txt")
info = json.loads((out/"build.json").read_bytes())
guide = (src/"README.md").read_text(encoding="utf-8")
(out/"Lisez-moi.md").write_text(guide.replace("{{modelName}}", info["modelName"]).replace("{{executable}}", exe.name), encoding="utf-8")
for file in gen.glob("*.hpp"):
    shutil.copy2(file,out)
shutil.copytree(src.parent,out/"sources",ignore=shutil.ignore_patterns("__pycache__"))
shutil.copy2("engine/src/contract/sc-dsp.json",out/"sources")
shutil.move(out/"Profile.h",out/"sources"/"Profile.h")
shutil.copy2("console.png",out)
shutil.copy2(".github/workflows/mixxx-portable.yml",out/"sources")
for name in ["Qt6Core","Qt6Gui","Qt6Widgets"]:
    if not (out/(name+".dll")).exists():
        raise RuntimeError(f"Missing {name}")
