"""Build the dedicated SuperCollider server used for WASAPI exclusive on Windows."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess


def run(*args, **kwargs):
    return subprocess.run(list(map(str, args)), check=True, **kwargs)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="Checkout of SuperCollider 3.14.1 from the release workflow")
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    source = args.source.resolve()
    output = args.output.resolve()
    reference = "426edf6d8742e1cc3bd85b51ca0c4e595d37a903"
    commit = run("git", "-C", source, "rev-parse", "HEAD", capture_output=True, text=True).stdout.strip()
    if commit != reference:
        raise SystemExit(f"SuperCollider version mismatch: {commit}")

    patch = Path(__file__).with_name("exclusive.patch").resolve()
    run("git", "-C", source, "apply", "--recount", patch)
    vcpkg = Path(os.environ["VCPKG_INSTALLATION_ROOT"])
    deps = vcpkg / "installed" / "x64-windows"
    run(vcpkg / "vcpkg.exe", "install", "libsndfile:x64-windows", "fftw3:x64-windows")

    build = source.parent / "scsynth-exclusive-build"
    run("cmake", "-S", source, "-B", build,
        "-G", "Visual Studio 17 2022", "-A", "x64",
        f"-DCMAKE_TOOLCHAIN_FILE={vcpkg / 'scripts/buildsystems/vcpkg.cmake'}",
        "-DVCPKG_TARGET_TRIPLET=x64-windows",
        f"-DFFTW3F_LIBRARY_DIR={deps / 'bin'}", f"-DSNDFILE_LIBRARY_DIR={deps / 'bin'}",
        "-DSC_QT=OFF", "-DSC_IDE=OFF", "-DSCLANG_SERVER=OFF", "-DSC_ABLETON_LINK=OFF",
        "-DSC_HIDAPI=OFF", "-DSUPERNOVA=OFF", "-DENABLE_TESTSUITE=OFF",
        "-DSYSTEM_PORTAUDIO=OFF", "-DPA_USE_ASIO=OFF", "-DPA_USE_WDMKS=OFF",
        "-DPA_USE_DSOUND=OFF", "-DPA_USE_WMME=OFF", "-DPA_USE_WASAPI=ON")
    run("cmake", "--build", build, "--config", "Release", "--target", "scsynth", "--parallel", "3")

    executable = build / "server/scsynth/Release/scsynth.exe"
    output.mkdir(parents=True, exist_ok=True)
    shutil.copy2(executable, output)
    for dll in (deps / "bin").glob("*.dll"):
        shutil.copy2(dll, output)
    for license_file in (deps / "share").glob("*/copyright"):
        target = output / "licenses" / license_file.parent.name
        target.mkdir(parents=True, exist_ok=True)
        shutil.copy2(license_file, target)
    shutil.copy2(source / "COPYING", output)
    shutil.copy2(patch, output)
    shutil.copy2(Path(__file__), output)
    (output / "source.txt").write_text(
        f"https://github.com/supercollider/supercollider/tree/{reference}\n"
        "Apply exclusive.patch with git apply --recount. Build instructions in build.py.\n",
        encoding="utf-8"
    )
    verify = subprocess.run(
        [str(output / executable.name), "-u", "57981", "-i", "2", "-o", "2",
         "-H", "SCMixer-test-missing-input", "SCMixer-test-missing-output"],
        cwd=output, capture_output=True, timeout=30
    )
    log = verify.stdout + verify.stderr
    print(log.decode(errors="replace"))
    if verify.returncode == 0 or b"WASAPI exclusive requires both exact endpoints" not in log:
        raise SystemExit("Exclusive scsynth did not reject missing endpoints without fallback")


if __name__ == "__main__":
    main()
