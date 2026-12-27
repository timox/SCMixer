"""Generate and verify the portable console's Windows version resource."""
from pathlib import Path
import hashlib
import json
import os
import re
import subprocess


def stamp(folder):
    model = folder / "model.json"
    manifest = json.loads(model.read_bytes())
    version = manifest["version"]
    name = manifest["name"]
    # Restrict the resource fields and filenames to safe characters.
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9 -]*", name):
        raise ValueError("Invalid portable model name")
    slug = re.sub(r"[ -]+", "-", name)
    major, minor, patch = map(int, version.split("."))
    run = int(os.environ["GITHUB_RUN_NUMBER"])
    attempt = int(os.environ["GITHUB_RUN_ATTEMPT"])
    commit = os.environ["GITHUB_SHA"]
    digest = hashlib.sha256(model.read_bytes()).hexdigest()
    numbers = (major, minor, patch, run)
    if not all(0 <= n <= 65535 for n in numbers):
        raise ValueError("VERSIONINFO requires four unsigned 16-bit integers")
    numeric = ",".join(map(str, numbers))
    label = f"{version}-build.{run}" + (f"-r{attempt}" if attempt > 1 else "")
    base = f"SCMixer-{slug}-{label}"
    info = dict(modelName=name, version=label, fileVersion=list(numbers), executable=base+".exe",
                commit=commit, modelSha256=digest, run=os.environ["GITHUB_RUN_ID"], attempt=attempt)
    if "model" in manifest:
        info["model"] = manifest["model"]
    (folder / "build.json").write_text(json.dumps(info, indent=2))
    icon_entry = ""
    if "iconSha256" in manifest:
        icon = folder / "portable.ico"
        if hashlib.sha256(icon.read_bytes()).hexdigest() != manifest["iconSha256"]:
            raise ValueError("Empreinte de l’icône incohérente")
        # Pass the fixed filename via windres's include directory, keeping the RC source ASCII.
        icon_entry = '1 ICON "portable.ico"'
    Path("version.rc").write_text(f'''
{icon_entry}
1 VERSIONINFO
FILEVERSION {numeric}
PRODUCTVERSION {numeric}
FILEOS 0x40004
FILETYPE 1
BEGIN
 BLOCK "StringFileInfo"
 BEGIN
  BLOCK "040904B0"
  BEGIN
   VALUE "FileDescription", "{name}"
   VALUE "ProductName", "{name}"
   VALUE "FileVersion", "{label}"
   VALUE "ProductVersion", "{label}"
   VALUE "OriginalFilename", "{base}.exe"
   VALUE "Comments", "SCMixer {commit} / model.json SHA256 {digest}"
  END
 END
 BLOCK "VarFileInfo"
 BEGIN
  VALUE "Translation", 0x409, 1200
 END
END
''', encoding="ascii")
    subprocess.run(["windres", "version.rc", "-I", str(folder), "-O", "coff", "-o", "version.o"], check=True)
    with open(os.environ["GITHUB_OUTPUT"], "a") as output:
        print(f"base={base}", file=output)
    return folder / info["executable"]


def verify_compile_options(folder, info):
    """Bind the generated compilation record to the packaged build/model."""
    path = folder / "compile-options.json"
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != info.get("compileOptionsSha256"):
        raise RuntimeError("Empreinte des options de compilation incohérente")
    if json.loads(data)["modelSha256"] != info["modelSha256"]:
        raise RuntimeError("Options de compilation d’un autre modèle")


def verify():
    import ctypes as c
    info = json.loads(Path("build.json").read_bytes())
    exe = str(Path(info["executable"]).resolve())
    api = c.windll.version
    size = api.GetFileVersionInfoSizeW(exe, None)
    buf = c.create_string_buffer(size)
    if not size or not api.GetFileVersionInfoW(exe, 0, size, buf):
        raise RuntimeError("Missing VERSIONINFO")

    def query(key):
        ptr, length = c.c_void_p(), c.c_uint()
        if not api.VerQueryValueW(buf, key, c.byref(ptr), c.byref(length)):
            raise RuntimeError(f"Missing resource {key}")
        return ptr

    fixed = c.cast(query("\\"), c.POINTER(c.c_uint32))
    major, minor, patch, run = info["fileVersion"]
    words = [(major << 16) | minor, (patch << 16) | run]
    if fixed[2:6] != words * 2:
        raise RuntimeError("Unexpected Windows file/product version")
    for key, value in [("FileDescription", info["modelName"]), ("ProductName", info["modelName"]),
                       ("FileVersion", info["version"]), ("ProductVersion", info["version"]),
                       ("OriginalFilename", info["executable"])]:
        if c.wstring_at(query("\\StringFileInfo\\040904B0\\" + key)) != value:
            raise RuntimeError(f"Incorrect {key}")
    if info["commit"] != os.environ["GITHUB_SHA"] or info["modelSha256"] != hashlib.sha256(Path("model.json").read_bytes()).hexdigest():
        raise RuntimeError("Incorrect commit or model")
    manifest = json.loads(Path("model.json").read_bytes())
    verify_compile_options(Path("."), info)
    if info.get("model") != manifest.get("model"):
        raise RuntimeError("Références du modèle incohérentes")
    if "iconSha256" in manifest:
        kernel = c.windll.kernel32
        kernel.LoadLibraryExW.argtypes = [c.c_wchar_p, c.c_void_p, c.c_uint32]
        kernel.LoadLibraryExW.restype = c.c_void_p
        kernel.FindResourceW.argtypes = [c.c_void_p, c.c_void_p, c.c_void_p]
        kernel.FindResourceW.restype = c.c_void_p
        kernel.FreeLibrary.argtypes = [c.c_void_p]
        module = kernel.LoadLibraryExW(exe, None, 2)  # LOAD_LIBRARY_AS_DATAFILE
        if not module:
            raise RuntimeError("Impossible de lire l’icône de l’exécutable")
        try:
            if not kernel.FindResourceW(module, 1, 14):  # RT_GROUP_ICON
                raise RuntimeError("Icône personnalisée absente de l’exécutable")
        finally:
            kernel.FreeLibrary(module)
    print(info, flush=True)
    for name in ("Qt6Core", "Qt6Gui", "Qt6Widgets"):
        if not Path(name + ".dll").is_file():
            raise RuntimeError(f"Missing {name}")


if __name__ == "__main__":
    verify()
