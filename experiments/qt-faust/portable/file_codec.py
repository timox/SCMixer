"""Reuse the installer vcpkg dependency path, retaining its exact notices/provenance.
Runs on the build worker, never in the application or its audio callback.
"""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

HERE=Path(__file__).resolve().parent
TRIPLET="x64-scmixer-codec"


def prepare(work):
    work=Path(work).resolve()
    vcpkg=Path(os.environ["VCPKG_INSTALLATION_ROOT"]).resolve()
    commit=subprocess.check_output(["git","-C",str(vcpkg),"rev-parse","HEAD"],text=True).strip()
    subprocess.run([str(vcpkg/"vcpkg.exe"),"install",f"libsndfile:{TRIPLET}",
                    f"--overlay-triplets={HERE}",f"--x-install-root={work}"],check=True)
    root=work/TRIPLET
    if not (root/"bin/sndfile.dll").is_file() or not (root/"include/sndfile.h").is_file():
        raise RuntimeError("Dépendance libsndfile incomplète après fabrication vcpkg")
    if not (root/"share/libsndfile/copyright").is_file():
        raise RuntimeError("Notice libsndfile absente du paquet vcpkg")
    info={"root":str(root),"vcpkgCommit":commit,"triplet":TRIPLET,
          "statusSha256":hashlib.sha256((work/"vcpkg/status").read_bytes()).hexdigest()}
    (work/"codec.json").write_text(json.dumps(info,indent=2),encoding="utf-8")
    return info


def package(info,out):
    root=Path(info["root"]);out=Path(out)
    notices=out/"licenses/file-codecs";notices.mkdir(parents=True)
    binaries={}
    for dll in sorted((root/"bin").glob("*.dll")):
        shutil.copy2(dll,out)
        binaries[dll.name]=hashlib.sha256(dll.read_bytes()).hexdigest()
    # The isolated install root contains only libsndfile and its dependencies.
    # Reuse the installer's copyright files, rather than invent codec notices.
    for copyright in sorted((root/"share").glob("*/copyright")):
        folder=notices/copyright.parent.name;folder.mkdir()
        shutil.copy2(copyright,folder/"copyright")
    source=out/"sources/file-codecs";source.mkdir(parents=True)
    shutil.copy2(root.parent/"vcpkg/status",source/"vcpkg-status.txt")
    shutil.copy2(HERE/f"{TRIPLET}.cmake",source)
    shutil.copy2(HERE/"file_codec.py",source)
    (source/"README.md").write_text(
        "libsndfile and codec sources/build recipes: https://github.com/microsoft/vcpkg/tree/"+
        info["vcpkgCommit"]+"/ports\nExact package versions: vcpkg-status.txt.\n"
        "Rebuild with this vcpkg commit and file_codec.py; the DLLs can be replaced without relinking SCMixer.\n",
        encoding="utf-8")
    return {**info,"binaries":binaries}


if __name__=="__main__":
    prepare(sys.argv[1])
