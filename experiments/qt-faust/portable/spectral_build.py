"""Build the common SC-VST spectral kernels once per portable audio target."""
from pathlib import Path

from compile_options import run_faust

SOURCE = Path(__file__).resolve().parent / "spectral"
EFFECTS = {"Brume", "Banquise", "Peigne", "Portail", "Silhouette", "Eclats"}


def compile_kernels(record, run, faust, lib, gen, out):
    includes = ["#pragma once"]
    for source in sorted(SOURCE.glob("*.dsp")):
        name = source.stem
        header = out / f"dAcid_{name}.hpp"
        # Prefix differences accumulate in double. Faust 2.79.3 cannot apply
        # flush-to-zero to the block clock in the control kernel.
        flags = ["-double" if name == "smear" else "-single", "-ftz", "0" if name == "control" else "2"]
        run_faust(record, run, [faust, "-I", lib, "-I", gen, "-lang", "cpp", *flags,
                                "-cn", "Fx" + name, source.name, "-o", header], source, cwd=SOURCE)
        includes.extend(["#undef FAUSTCLASS", f'#include "{header.name}"'])
    includes.append('#include "spectral/Acid.h"')
    (out / "dAcid.hpp").write_text("\n".join(includes) + "\n", encoding="utf-8")
