"""SynthDefs of a portable model translated by FaustCollision, then compiled by Faust into Dsps.h.

Steps (build.py): the engine writes the sclang script (engine/tools/portable-sc.mjs, which validates every
SynthDef and rebuilds variants from their formula), sclang builds each SynthDef with the mxPortable metadata,
FaustCollision translates them, Faust produces one C++ class per SynthDef (d0, d1...).
"""
import eq_controls
from compile_options import run_faust
import stereo_eq
import lean
import native_biquads
import json
import math
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
HERE = Path(__file__).resolve().parent


def run(*cmd, **kwargs):
    print(*cmd, flush=True)
    subprocess.run([str(c) for c in cmd], check=True, timeout=600, **kwargs)


def sclang_config(work):
    """sclang reads the portable trigger override only for this build (SystemOverwrites)."""
    config = work / "portable-sclang.yaml"
    config.write_text("includePaths:\n  - " + json.dumps(str(HERE / "sc")) + "\nexcludePaths: []\n"
                      "postInlineWarnings: false\n", encoding="utf-8")
    return config


def write_metas(project):
    """FaustCollision needs a spec per read control. Values are written to the zones directly, never clamped."""
    synthdefs, meta = project / "build/synthdefs", project / "build/meta"
    meta.mkdir(parents=True, exist_ok=True)
    controls = {}
    for path in sorted(synthdefs.glob("d*.controls"), key=lambda p: int(p.stem[1:])):
        name = path.stem
        controls[name] = defaults(project, name)
        specs = {key: dict(min=min(-1.0e9, value), max=max(1.0e9, value), default=value, warp="lin")
                 for key, value in controls[name].items()}
        (meta / f"{name}.json").write_text(json.dumps(dict(
            name=name, scsyndef=str((synthdefs / f"{name}.scsyndef").resolve()), specs=specs)), encoding="utf-8")
    return controls


SLIDER = re.compile(r'hslider\("([A-Za-z][A-Za-z0-9]*)')


def defaults(project, name):
    """Default value of every control of a portable SynthDef, as sclang wrote it."""
    result = {}
    path = project / "build/synthdefs" / f"{name}.controls"
    for line in path.read_text(encoding="utf-8").splitlines():
        key, _, value = line.partition(" ")
        try:
            number = float(value)
        except ValueError as error:
            raise ValueError(f"{name}: contrôle {key!r}, valeur invalide {value!r}") from error
        if not math.isfinite(number) or not key or key in result:
            raise ValueError(f"{name}: contrôle invalide ou dupliqué {line!r}")
        result[key] = number
    return result


def compile_faust(project, controls, faust, lib, out, *, vectorize=True, record=None):
    """Per SynthDef: select the compilation path before invoking Faust; any failure is terminal."""
    gen = project / "build/faust"
    entries = []
    for name, known in controls.items():
        dsp = gen / f"{name}.dsp"
        if not dsp.is_file():
            raise RuntimeError(f"FaustCollision n’a pas traduit {name}")
        header = out / f"{name}.hpp"
        flags = [faust, "-I", lib, "-lang", "cpp", "-single", "-cn", name]
        original = dsp.read_text(encoding="utf-8")
        used = sorted(set(SLIDER.findall(original)))
        missing = [c for c in used if c not in known]
        if missing:
            raise RuntimeError(f"{name} lit des contrôles inconnus de sa SynthDef : {missing}")

        source = original
        split = eq_controls.split(source)
        if split:
            source, control, count = split
            stereo = stereo_eq.extract(source, control, count)
            if stereo:
                source, control, count, indices = stereo
        optimized, sections = native_biquads.lower(native_biquads.share_eq_branches(source))
        if not (split or sections):
            run_faust(record, run, [*flags, dsp.name, "-o", header], dsp, cwd=gen)
        else:
            if split:
                ctrl = gen / f"{name}Controls.dsp"
                ctrl.write_text(control, encoding="utf-8")
                run_faust(record, run, [*flags[:-1], ctrl.stem, "-sts", ctrl.name, "-o", ctrl.with_suffix(".hpp")],
                          ctrl, cwd=gen)
            candidate = gen / f"{name}_native.dsp"
            candidate.write_text(optimized, encoding="utf-8")
            run_faust(record, run, [*flags, "-sts", candidate.name, "-o", header], candidate, cwd=gen)
            bound = header.read_text(encoding="utf-8")
            if sections:
                bound = native_biquads.bind(bound, name, sections, vectorize=vectorize and not split)
                if not bound:
                    raise RuntimeError(f"{name}: disposition des appels biquad natifs non prise en charge")
            if split:
                bound = eq_controls.bind(bound, name, ctrl.with_suffix(".hpp").read_text(encoding="utf-8"), count)
                if not bound:
                    raise RuntimeError(f"{name}: intégration des contrôles EQ non prise en charge")
                if stereo:
                    bound = stereo_eq.bind(bound, count, indices)
                    if not bound:
                        raise RuntimeError(f"{name}: intégration EQ stéréo non prise en charge")
            header.write_text(bound, encoding="utf-8")
            print(f"{name}: {len(sections)} native double biquads, {count if split else 0} block controls", flush=True)
        entries.append({c: known[c] for c in used})
    return entries


def write_header(names, controls, out):
    """Dsps.h: one Faust class per SynthDef, a factory and the controls each class really reads."""
    lines = ["#pragma once", "#include <faust/dsp/dsp.h>", "#include <faust/gui/MapUI.h>", "#include <faust/gui/meta.h>"]
    for name in names:
        lines += ["#undef FAUSTCLASS", f'#include "{name}.hpp"']
    lines += ["inline constexpr int defCount=" + str(len(names)) + ";",
              "inline dsp *makeDef(int index)", "{", "    switch (index) {"]
    lines += [f"    case {i}: return new {name}();" for i, name in enumerate(names)]
    lines += ["    default: return nullptr;", "    }", "}"]
    for i, used in enumerate(controls):
        lines.append(f"inline constexpr const char *defControls{i}[]=" +
                     "{" + ",".join(json.dumps(c) for c in list(used) + [""]) + "};")
    lines.append("inline constexpr const char *const *defControls[]={" +
                 ",".join(f"defControls{i}" for i in range(len(names))) + "};")
    (out / "Dsps.h").write_text("\n".join(lines) + "\n", encoding="utf-8")


def generate_dsps(defs, work, out, sclang, faust, lib, fc, *, vectorize=True, played=None, widths=(), record=None):
    """defs: list from the exported graph. Returns, per SynthDef, the controls read by its Faust class and their
    default. `played`: folder of the SynthDefs of a portable played by SuperCollider, with the operations of its lanes,
    of these `widths`."""
    work.mkdir(parents=True, exist_ok=True)
    (work / "build/synthdefs").mkdir(parents=True, exist_ok=True)
    defs_json = work / "defs.json"
    defs_json.write_text(json.dumps(defs), encoding="utf-8")
    script = work / "portable.scd"
    run("node", ROOT / "engine/tools/portable-sc.mjs", defs_json, script, work / "build/synthdefs", *([played, ",".join(map(str, sorted(set(widths))))] if played else []))
    run(sclang, "-l", sclang_config(work), "-D", script, cwd=Path(sclang).parent)
    defaults_by_name = write_metas(work)
    names = list(defaults_by_name)
    if names != [f"d{i}" for i in range(len(defs))]:
        raise RuntimeError("sclang n’a pas construit toutes les SynthDefs portables")
    if played and any(not (played / f"s{i}.scsyndef").is_file() for i in range(len(defs))):
        raise RuntimeError("sclang n’a pas construit toutes les SynthDefs jouées")
    # Same interpreter as the build: numpy is installed there (setup-python), not in the MinGW PATH.
    run(sys.executable, HERE / "translate_portable.py", "--project", work, "--no-sclang", cwd=fc)
    controls = compile_faust(work, defaults_by_name, faust, lib, out, vectorize=vectorize, record=record)
    for name in names:
        header = out / f"{name}.hpp"
        header.write_text(lean.once_per_block(header.read_text(encoding="utf-8")), encoding="utf-8")
    for name, definition in zip(names, defs):
        if definition["name"] == "mx_mix_2":
            header = out / f"{name}.hpp"
            original = header.read_text(encoding="utf-8")
            optimized = re.sub(r"(?<![\w:.])fmaf\(", "mxmix::madd(", original)
            if optimized != original:
                header.write_text('#include "MixArithmetic.h"\n' + optimized, encoding="utf-8")
    write_header(names, controls, out)
    return controls
