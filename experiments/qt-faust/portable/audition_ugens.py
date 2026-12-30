"""Build SCMixer's native Faust UGens when packaging the editor, never at playback."""
import argparse
import json
import os
from pathlib import Path
import re
import tempfile

from faust_ui import sliders
from portable_defs import HERE, ROOT, generate_dsps, run
import spectral_fft


def build(args, work):
    effects = json.loads((ROOT / "engine/src/contract/faust-dsp.json").read_bytes())["effects"]
    defs = [dict(name=e["id"], width=2, faust=dict(id=e["id"], sourceSha256=e["descriptor"]["sourceSha256"]))
            for e in effects]
    generate_dsps(defs, work / "plan", work, None, args.faust, args.lib, args.fc, vectorize=False)
    # Faust's supercollider.cpp architecture handles allocation, control zones and audio callbacks.
    architecture = (args.arch / "supercollider.cpp").read_text(encoding="utf-8")
    args.out.mkdir(parents=True, exist_ok=True)
    for i, effect in enumerate(effects):
        name = "MxF" + effect["descriptor"]["sourceSha256"][:24]
        info = json.loads((work / f"plan/build/faust/d{i}.dsp.json").read_bytes())
        labels = [slider["label"] for slider in sliders(info["ui"])]
        if any(not re.fullmatch(r"[a-zA-Z][a-zA-Z0-9_]*", key) for key in labels):
            raise ValueError(f"Invalid parameter in {effect['id']}")
        # Several effects declare the same Faust name. Bind the SC class to the source revision.
        header = work / f"d{i}.hpp"
        source, count = re.subn(r'declare\("name", "[^"]*"\)', f'declare("name", "{name}")',
                                header.read_text(encoding="utf-8"))
        if count != 1:
            raise ValueError(f"Expected one name in {effect['id']}")
        header.write_text(source, encoding="utf-8")
        unit = f'#include "d{i}.hpp"\n#undef FAUSTCLASS\nusing mydsp = d{i};\n#define FAUSTCLASS mydsp'
        cpp = work / f"{name}.cpp"
        cpp.write_text('#include <faust/gui/MapUI.h>\n#include <faust/gui/meta.h>\n' +
                       architecture.replace("<<includeIntrinsic>>", "").replace("<<includeclass>>", unit),
                       encoding="utf-8")
        windows = os.name == "nt"
        flags = ["-static", "-Wl,--export-all-symbols"] if windows else ["-fPIC", "-fvisibility=hidden"]
        if effect["descriptor"].get("spectral"):
            flags += spectral_fft.flags(work)
        run(args.cxx, "-std=c++20", "-O2", "-ffp-contract=off", "-shared", "-DNOMINMAX", "-DSCMIXER_SC_PLUGIN",
            "-I", args.arch, "-I", HERE, *(f"-I{args.sc / d}" for d in ("plugin_interface", "common", "server")),
            cpp, *flags, "-o", args.out / (name + (".scx" if windows else ".so")))
        controls = ", ".join("'" + key + "'" for key in labels)
        (args.out / (name + ".sc")).write_text(f"""{name} : MultiOutUGen {{
    *ar {{ |signal, params| ^this.multiNewList([\\audio] ++ signal ++ #[{controls}].collect {{ |key| params.at(key) }}) }}
    init {{ arg ... args; inputs = args; ^this.initOutputs(2, rate) }}
}}
""", encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for key in ("faust", "lib", "arch", "fc", "sc", "out"):
        parser.add_argument("--" + key, required=True, type=Path)
    parser.add_argument("--cxx", default="g++")
    with tempfile.TemporaryDirectory() as directory:
        build(parser.parse_args(), Path(directory))
