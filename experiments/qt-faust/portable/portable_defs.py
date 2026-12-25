"""SynthDefs of a portable model translated by FaustCollision, then compiled by Faust into Dsps.h.

Steps (build.py): the engine writes the sclang script (engine/tools/portable-sc.mjs, which validates every
SynthDef and rebuilds variants from their formula), sclang builds each SynthDef with the mxPortable metadata,
FaustCollision translates them, Faust produces one C++ class per SynthDef (d0, d1...).
"""
import eq_controls
import stereo_eq
import lean
import native_biquads
import json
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
    names = []
    for controls in sorted(synthdefs.glob("d*.controls"), key=lambda p: int(p.stem[1:])):
        specs = {}
        for line in controls.read_text(encoding="utf-8").splitlines():
            key, _, value = line.partition(" ")
            try:
                default = float(value)
            except ValueError:
                default = 0.0
            specs[key] = dict(min=min(-1.0e9, default), max=max(1.0e9, default), default=default, warp="lin")
        name = controls.stem
        (meta / f"{name}.json").write_text(json.dumps(dict(
            name=name, scsyndef=str((synthdefs / f"{name}.scsyndef").resolve()), specs=specs)), encoding="utf-8")
        names.append(name)
    return names


SLIDER = re.compile(r'hslider\("([A-Za-z][A-Za-z0-9]*)')


def defaults(project, name):
    """Default value of every control of a portable SynthDef, as sclang wrote it."""
    result = {}
    for line in (project / "build/synthdefs" / f"{name}.controls").read_text(encoding="utf-8").splitlines():
        key, _, value = line.partition(" ")
        try:
            result[key] = float(value)
        except ValueError:
            result[key] = 0.0
    return result


def compile_faust(project, names, faust, lib, out, *, vectorize=True):
    """Per SynthDef: the controls its Faust class really reads, with their SynthDef default."""
    gen = project / "build/faust"
    entries = []
    for name in names:
        dsp = gen / f"{name}.dsp"
        if not dsp.is_file():
            raise RuntimeError(f"FaustCollision n’a pas traduit {name}")
        header = out / f"{name}.hpp"
        flags = [faust, "-I", lib, "-lang", "cpp", "-single", "-cn", name]
        source = dsp.read_text(encoding="utf-8")
        bound = None
        try:
            split = eq_controls.split(source)
            if split:
                source, control, count = split
                stereo = stereo_eq.extract(source, control, count)
                if stereo:
                    source, control, count, indices = stereo
                ctrl = gen / f"{name}Controls.dsp"
                ctrl.write_text(control, encoding="utf-8")
                run(*flags[:-1], ctrl.stem, "-sts", ctrl.name, "-o", ctrl.with_suffix(".hpp"), cwd=gen)
            optimized, sections = native_biquads.lower(native_biquads.share_eq_branches(source))
            if sections:
                candidate = gen / f"{name}_native.dsp"
                candidate.write_text(optimized, encoding="utf-8")
                run(*flags, "-sts", candidate.name, "-o", header, cwd=gen)
                bound = native_biquads.bind(header.read_text(encoding="utf-8"), name, sections, vectorize=vectorize and not split)
                if bound and split:
                    bound = eq_controls.bind(bound, name, ctrl.with_suffix(".hpp").read_text(encoding="utf-8"), count)
                    if bound and stereo:
                        bound = stereo_eq.bind(bound, count, indices)
                if bound:
                    header.write_text(bound, encoding="utf-8")
                    print(f"{name}: {len(sections)} native double biquads, {count if split else 0} block controls", flush=True)
                else:
                    print(f"{name}: native call layout unsupported, keeping FaustCollision", flush=True)
        except subprocess.CalledProcessError:
            print(f"{name}: native compilation failed, keeping FaustCollision", flush=True)
        if not bound:
            run(*flags, dsp.name, "-o", header, cwd=gen)
        known = defaults(project, name)
        used = sorted(set(SLIDER.findall(dsp.read_text(encoding="utf-8"))))
        missing = [c for c in used if c not in known]
        if missing:
            raise RuntimeError(f"{name} lit des contrôles inconnus de sa SynthDef : {missing}")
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


def generate_dsps(defs, work, out, sclang, faust, lib, fc, *, vectorize=True, played=None, widths=()):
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
    names = write_metas(work)
    if names != [f"d{i}" for i in range(len(defs))]:
        raise RuntimeError("sclang n’a pas construit toutes les SynthDefs portables")
    if played and any(not (played / f"s{i}.scsyndef").is_file() for i in range(len(defs))):
        raise RuntimeError("sclang n’a pas construit toutes les SynthDefs jouées")
    # Same interpreter as the build: numpy is installed there (setup-python), not in the MinGW PATH.
    run(sys.executable, HERE / "translate_portable.py", "--project", work, "--no-sclang", cwd=fc)
    controls = compile_faust(work, names, faust, lib, out, vectorize=vectorize)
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
