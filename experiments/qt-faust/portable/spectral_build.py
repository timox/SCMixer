"""Build the common SC-VST spectral kernels once per portable audio target."""
from pathlib import Path

from compile_options import run_faust

SOURCE = Path(__file__).resolve().parent / "spectral"
EFFECTS = {"Brume", "Banquise", "Peigne", "Portail", "Silhouette", "Eclats"}


def prepare_kernels():
    # Prefix differences accumulate in double. Faust 2.79.3 cannot apply
    # flush-to-zero to the block clock in the control kernel.
    return [(path, "-double" if path.stem == "smear" else "-single", "0" if path.stem == "control" else "2")
            for path in sorted(SOURCE.glob("*.dsp"))]


def compile_kernels(kernels, record, run, faust, lib, gen, out):
    includes = ["#pragma once"]
    for source, precision, ftz in kernels:
        name = source.stem
        header = out / f"dAcid_{name}.hpp"
        flags = [precision, "-ftz", ftz]
        run_faust(record, run, [faust, "-I", lib, "-I", gen, "-lang", "cpp", *flags,
                                "-cn", "Fx" + name, source.name, "-o", header], source, cwd=SOURCE)
        includes.extend(["#undef FAUSTCLASS", f'#include "{header.name}"'])
    includes.append('#include "spectral/Acid.h"')
    (out / "dAcid.hpp").write_text("\n".join(includes) + "\n", encoding="utf-8")
