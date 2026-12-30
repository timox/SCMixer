"""Package the catalog alongside the existing SC plugins. Run only on build workers."""
import hashlib
import os
from pathlib import Path
import subprocess
import sys
import tarfile
import urllib.request

repo = Path(__file__).resolve().parents[1]
headers, output, work = (Path(arg).resolve() for arg in sys.argv[1:])
work.mkdir(parents=True, exist_ok=True)
os.chdir(work)


def run(*args):
    subprocess.run(args, check=True)


def download(name, digest):
    if not Path(name).exists():
        urllib.request.urlretrieve("https://github.com/grame-cncm/faust/releases/download/2.95.5/" + name, name)
    with open(name, "rb") as f:
        if hashlib.file_digest(f, "sha256").hexdigest() != digest:
            raise ValueError(f"Invalid digest for {name}")


revision = "df1fc95e8ffc453b85e6a56276a56f494c8bd22e"
if not Path("fc/.git").exists():
    run("git", "init", "fc")
    run("git", "-C", "fc", "fetch", "--depth=1", "https://github.com/vanderaalle/faustcollision.git", revision)
run("git", "-C", "fc", "checkout", "--detach", revision)
run("git", "-C", "fc", "diff", "--exit-code", "HEAD")
archive = "faust-2.95.5.tar.gz"
download(archive, "0ae56172af8b44199b7cecf4ac96fc613a6ead69b8e244bd524464e5e4a1b98e")
source = work / "faust-2.95.5"
with tarfile.open(archive) as tar:
    tar.extractall(filter="data")
if os.name == "nt":
    installer = "Faust-2.95.5-win64.exe"
    download(installer, "2f834c09f59e0af4f541b23a9dc9b6525d0cfd9499989ee3b1754c5876134f7f")
    run("7z", "x", installer, "-owin", "-y", "-bso0")
    compiler = next((work / "win").rglob("faust.exe"))
else:
    build = source / "build"
    run("cmake", "-S", build, "-B", "compiler", "-G", "Ninja", "-C", build / "backends/light.cmake",
        "-C", build / "targets/regular.cmake", "-DCMAKE_BUILD_TYPE=Release", "-DINCLUDE_LLVM=OFF",
        "-DINCLUDE_HTTP=OFF", "-DINCLUDE_OSC=OFF",
        "-DCMAKE_POLICY_VERSION_MINIMUM=3.5")
    run("cmake", "--build", "compiler", "--target", "faust", "--parallel", "3")
    compiler = build / "bin/faust"
run(sys.executable, repo / "experiments/qt-faust/portable/audition_ugens.py",
    "--faust", compiler, "--lib", source / "libraries", "--arch", source / "architecture",
    "--sc", headers, "--fc", work / "fc", "--out", output)
