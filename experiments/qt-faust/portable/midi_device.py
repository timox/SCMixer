"""midi-device.exe: the virtual MIDI device of a portable, built with the MSVC of the runner. Windows MIDI Services must be
present on the computer that plays; the package of Microsoft only brings the interface to it (MIT licence)."""
import hashlib
import os
import subprocess
import urllib.request
import zipfile
from pathlib import Path

PACKAGE = "https://github.com/microsoft/MIDI/releases/download/inbox-preview-11/Windows.Devices.Midi2.0.99.92-preview.11.nupkg"
DIGEST = "13afc6e6da2adac309ab8c174352f46f1c0ebe2d79e65475bd6274defb73df74"
LICENCE = """MIT License

Copyright (c) Microsoft Corporation.

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation
files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy,
modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the
Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the
Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE
WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE,
ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
"""


def build(source, work, target):
    """source: device.cpp. Leaves in `target` the program, the runtime of the package and its licence."""
    work.mkdir(parents=True, exist_ok=True)
    package = work / "midi2.zip"
    urllib.request.urlretrieve(PACKAGE, package)
    if hashlib.sha256(package.read_bytes()).hexdigest() != DIGEST:
        raise RuntimeError("Empreinte du paquet Windows MIDI Services inattendue")
    wanted = {name: work / Path(name).name for name in (
        "ref/native/Windows.Devices.Midi2.winmd", "runtimes/win-x64/native/Windows.Devices.Midi2.dll",
        "runtimes/win-x64/native/Windows.Devices.Midi2.pri")}
    with zipfile.ZipFile(package) as archive:
        for name, path in wanted.items():
            path.write_bytes(archive.read(name))
    programs = Path(os.environ["ProgramFiles(x86)"])
    kits = sorted((programs / "Windows Kits/10/bin").glob("10.*/x64/cppwinrt.exe"))
    if not kits:
        raise RuntimeError("cppwinrt.exe absent du SDK Windows")
    projection = work / "projection"
    subprocess.run([kits[-1], "-input", "sdk", "-input", work / "Windows.Devices.Midi2.winmd", "-output", projection],
                   check=True, timeout=600)
    studio = subprocess.run([programs / "Microsoft Visual Studio/Installer/vswhere.exe", "-latest", "-products", "*",
                             "-requires", "Microsoft.VisualStudio.Component.VC.Tools.x86.x64", "-property", "installationPath"],
                            check=True, capture_output=True, text=True).stdout.strip()
    if not studio:
        raise RuntimeError("Compilateur MSVC absent")
    target.mkdir(parents=True, exist_ok=True)
    # The static runtime of C++: nothing to install beside the program.
    script = work / "build.cmd"
    script.write_text("\n".join([
        "@echo off", f'call "{studio}\\VC\\Auxiliary\\Build\\vcvars64.bat" >nul || exit /b 1',
        f'cl /nologo /std:c++20 /EHsc /O2 /MT /bigobj /permissive- /utf-8 /DUNICODE /D_UNICODE /DNOMINMAX /DWIN32_LEAN_AND_MEAN '
        f'/I"{projection}" "{source}" /Fo"{work}\\device.obj" /Fe"{target}\\midi-device.exe" /link /SUBSYSTEM:CONSOLE '
        "windowsapp.lib ws2_32.lib advapi32.lib || exit /b 1", ""]), encoding="utf-8")
    subprocess.run(["cmd", "/c", script], check=True, timeout=600)
    for name in ("Windows.Devices.Midi2.dll", "Windows.Devices.Midi2.pri"):
        (target / name).write_bytes((work / name).read_bytes())
    (target / "Windows-MIDI-Services-LICENSE.txt").write_text(LICENCE, encoding="utf-8")
