"""Pinned build sources for the Link file component (also consumed by Builder)."""
from pathlib import Path
import json
import subprocess

HERE=Path(__file__).resolve().parent

def prepare(work):
    work=Path(work).resolve()
    manifest=json.loads((HERE/"link-file-dependencies.json").read_text(encoding="utf-8"))
    result={}
    for name,spec in manifest.items():
        target=work/name
        target.mkdir(parents=True,exist_ok=False)
        def git(*args):
            subprocess.run(["git","-C",str(target),*args],check=True,timeout=300)
        git("init")
        git("remote","add","origin","https://github.com/"+spec["repository"]+".git")
        git("fetch","--depth=1","origin",spec["revision"])
        git("checkout","--detach","FETCH_HEAD")
        if spec.get("submodules"):git("submodule","update","--init","--recursive","--depth=1")
        result[name]={**spec,"root":str(target)}
    return result

def flags(sources,work):
    # Consume the official SDK CMake target rather than copying platform definitions.
    work=Path(work).resolve();work.mkdir(parents=True,exist_ok=False)
    quote=lambda value:json.dumps(str(value).replace("\\","/"))
    (work/"empty.cpp").write_text("// SDK compile requirements only\n",encoding="utf-8")
    cmake=["cmake_minimum_required(VERSION 3.18)","project(LinkFileRequirements CXX)",
        "include("+quote(Path(sources["link"]["root"])/"AbletonLinkConfig.cmake")+")",
        "add_library(requirements OBJECT empty.cpp)","target_link_libraries(requirements PRIVATE Ableton::Link)",
        'file(GENERATE OUTPUT "${CMAKE_BINARY_DIR}/includes.txt" CONTENT "$<JOIN:$<TARGET_PROPERTY:requirements,INCLUDE_DIRECTORIES>,\\n>")',
        'file(GENERATE OUTPUT "${CMAKE_BINARY_DIR}/definitions.txt" CONTENT "$<JOIN:$<TARGET_PROPERTY:requirements,COMPILE_DEFINITIONS>,\\n>")']
    (work/"CMakeLists.txt").write_text("\n".join(cmake),encoding="utf-8")
    subprocess.run(["cmake","-S",str(work),"-B",str(work/"build"),"-G","MinGW Makefiles"],check=True,timeout=120)
    args=[]
    for name,prefix in (("includes","-I"),("definitions","-D")):
        args += [prefix+line for line in (work/"build"/(name+".txt")).read_text().splitlines() if line]
    for path in (Path(sources["stretch"]["root"])/"include",Path(sources["linear"]["root"])/"include",
                 Path(sources["timox"]["root"]),Path(sources["timox"]["root"])/"vendor"):
        args += ["-I",str(path)]
    args += ["-D_WIN32_WINNT=0x0A00","-DNTDDI_VERSION=0x0A000002","-DWIN32_LEAN_AND_MEAN"]
    return args

if __name__=="__main__":
    import sys
    root=Path(sys.argv[1]).resolve()
    sources=prepare(root)
    (root/"sources.json").write_text(json.dumps(sources,indent=2)+"\n",encoding="utf-8")
