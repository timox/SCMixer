from pathlib import Path
import subprocess as sp
import shutil
import os
import json
from profile_data import generate
from version import stamp

src = Path(__file__).resolve().parent
qt = Path(os.environ["QT_ROOT_DIR"])
gen = Path("win-bench/build/faust")
out = Path("Mixxx")
out.mkdir()
event = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text(encoding="utf-8"))
inputs = event.get("inputs", {})
profile = inputs.get("model", "")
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
verify = ["--verify-touchosc-audio"] if os.environ.get("VERIFY_TOUCHOSC_AUDIO") == "true" else []
for option in [[],["--generic"]]:
    report = Path("touchosc-audio-test.txt")
    if verify:
        report.unlink(missing_ok=True)
    try:
        run(exe.resolve(),"--test",*verify,*option,env=env)
    finally:
        if verify and report.is_file():
            print(report.read_text(encoding="utf-8"), flush=True)
            shutil.copy2(report, out/("touchosc-audio-x64.txt" if option else "touchosc-audio-native.txt"))
shutil.copy2("fc/LICENSE",out/"GPL-3.txt")
shutil.copy2(wasapi/"_deps/portaudio-src/LICENSE.txt",out/"PortAudio-LICENSE.txt")
info = json.loads((out/"build.json").read_bytes())
guide = (src/"README.md").read_text(encoding="utf-8")
(out/"Lisez-moi.md").write_text(guide.replace("{{modelName}}", info["modelName"]).replace("{{executable}}", exe.name), encoding="utf-8")
for file in gen.glob("*.hpp"):
    shutil.copy2(file,out)
shutil.copytree(src.parent,out/"sources",ignore=shutil.ignore_patterns("__pycache__"))
shutil.copy2("engine/src/contract/sc-dsp.json",out/"sources")
for header in ["Profile.h", "TouchOscProfile.h"]:
    shutil.move(out/header,out/"sources"/header)
shutil.copy2("console.png",out)
if Path("touchosc.png").is_file():
    shutil.copy2("touchosc.png",out)
shutil.copy2(".github/workflows/mixxx-portable.yml",out/"sources")
for name in ["Qt6Core","Qt6Gui","Qt6Widgets"]:
    if not (out/(name+".dll")).exists():
        raise RuntimeError(f"Missing {name}")
