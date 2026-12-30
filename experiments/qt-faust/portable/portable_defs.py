"""Portable definitions compiled by Faust into Dsps.h, translating only the SC definitions.

Steps (build.py): the engine writes the sclang script (engine/tools/portable-sc.mjs, which validates every
SynthDef and rebuilds variants from their formula), sclang builds each SynthDef with the mxPortable metadata,
FaustCollision translates them, Faust produces one C++ class per SynthDef (d0, d1...).
"""
import eq_controls
from compile_options import run_faust, faust_precision
from faust_ui import verify_faust_ui
import stereo_eq
import lean
import native_biquads
import spectral_build
import json
import math
import os
import re
import shutil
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
    paths = [HERE / "sc"]
    classlib = os.environ.get("SCMIXER_SC_CLASSLIB")
    if classlib:
        paths.append(Path(classlib).resolve(strict=True))
    config.write_text("includePaths:\n" + "".join("  - " + json.dumps(str(path)) + "\n" for path in paths)
                      + ("excludeDefaultPaths: true\n" if classlib else "")
                      + "excludePaths: []\npostInlineWarnings: false\n", encoding="utf-8")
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


def prepare_faust(project, controls):
    """Materialize the compiler inputs and native-binding plan once, before choosing a variant."""
    gen = project / "build/faust"
    plan = []
    kernels_planned = False
    for name, known in controls.items():
        dsp = gen / f"{name}.dsp"
        if not dsp.is_file():
            raise RuntimeError(f"FaustCollision n’a pas traduit {name}")
        descriptor_path = project / "build/synthdefs" / f"{name}.native.json"
        if descriptor_path.is_file():
            descriptor = json.loads(descriptor_path.read_text(encoding="utf-8"))
            environment = descriptor.get("compilerEnvironment", {})
            if environment not in ({}, {"FAUST_OPT": "FAUST_SIG_NO_NORM"}):
                raise ValueError("Environnement de compilation Faust natif non admis")
            spectral = descriptor.get("spectral")
            kernels = []
            if spectral is not None:
                if spectral not in spectral_build.EFFECTS or (descriptor["inputs"], descriptor["outputs"]) not in ((2, 2), (3, 2)):
                    raise ValueError("Invalid spectral stereo binding")
                if not kernels_planned:
                    kernels = spectral_build.prepare_kernels()
                    kernels_planned = True
            # Native source is already Faust: do not run the SC-specific rewrites.
            plan.append(dict(name=name, dsp=dsp, ctrl=None, sections=[], count=0,
                             indices=None, controls=known, kernels=kernels, descriptor=descriptor, environment=environment))
            continue
        original = dsp.read_text(encoding="utf-8")
        used = sorted(set(SLIDER.findall(original)))
        missing = [c for c in used if c not in known]
        if missing:
            raise RuntimeError(f"{name} lit des contrôles inconnus de sa SynthDef : {missing}")

        source = original
        split = eq_controls.split(source)
        ctrl = None
        stereo = None
        count = 0
        indices = None
        if split:
            source, control, count = split
            stereo = stereo_eq.extract(source, control, count)
            if stereo:
                source, control, count, indices = stereo
            ctrl = gen / f"{name}Controls.dsp"
            ctrl.write_text(control, encoding="utf-8")
        optimized, sections = native_biquads.lower(native_biquads.share_eq_branches(source))
        if split or sections:
            dsp = gen / f"{name}_native.dsp"
            dsp.write_text(optimized, encoding="utf-8")
        plan.append(dict(name=name, dsp=dsp, ctrl=ctrl, sections=sections, count=count,
                         indices=indices, controls={c: known[c] for c in used}))
    return plan


def compile_prepared(plan, faust, lib, out, *, vectorize=True, record=None, faust_options=()):
    """One explicit Faust compilation per prepared definition. An error is terminal."""
    entries = []
    for entry in plan:
        name, dsp, ctrl = entry["name"], entry["dsp"], entry["ctrl"]
        sections, count, indices = entry["sections"], entry["count"], entry["indices"]
        header = out / f"{name}.hpp"
        descriptor = entry.get("descriptor")
        flags = [faust, "-I", lib, "-lang", "cpp", faust_precision(descriptor), *faust_options, "-cn", name]
        gen = dsp.parent
        spectral = descriptor.get("spectral") if descriptor else None
        if spectral is not None:
            if entry["kernels"]:
                spectral_build.compile_kernels(entry["kernels"], record, run, faust, lib, gen, out)
            flags[-1] = name + "Buses"
        native = ctrl is not None or bool(sections)
        if ctrl is not None:
            ctrl_header = ctrl.with_suffix(".hpp")
            run_faust(record, run, [*flags[:-1], ctrl.stem, "-sts", ctrl.name, "-o", ctrl_header], ctrl, cwd=gen)
        extra = descriptor.get("compilerOptions", []) if descriptor else []
        if descriptor and descriptor.get("resources"):
            if extra != ["-double"]:
                raise ValueError("Le lecteur soundfile exige une ressource double et -double")
            flags.remove("-double")
        if extra not in ([], ["-ftz", "2"], ["-double"]):
            raise ValueError("Options de compilation natives non admises")
        run_faust(record, run, [*flags, *extra, *(["-sts"] if native else []), *(["-json"] if descriptor else []),
                                dsp.name, "-o", header], dsp, cwd=gen, environment=entry.get("environment"))
        if descriptor:
            info = json.loads(dsp.with_suffix(".dsp.json").read_text(encoding="utf-8"))
            io = (descriptor["inputs"] - 2, 11) if spectral else (descriptor["inputs"], descriptor["outputs"])
            verify_faust_ui(info, *io,
                            {p["id"]: p for p in descriptor["parameters"]},
                            resources=descriptor.get("resources", []), observations=descriptor.get("observations", []))
        if spectral:
            with header.open("a", encoding="utf-8") as stream:
                stream.write(f'\n#include "dAcid.hpp"\nusing {name} = acid::Stereo<{name}Buses, acid::{spectral}>;\n')
        if native:
            bound = header.read_text(encoding="utf-8")
            if sections:
                bound = native_biquads.bind(bound, name, sections, vectorize=vectorize and ctrl is None)
                if not bound:
                    raise RuntimeError(f"{name}: disposition des appels biquad natifs non prise en charge")
            if ctrl is not None:
                bound = eq_controls.bind(bound, name, ctrl_header.read_text(encoding="utf-8"), count)
                if not bound:
                    raise RuntimeError(f"{name}: intégration des contrôles EQ non prise en charge")
                if indices is not None:
                    bound = stereo_eq.bind(bound, count, indices)
                    if not bound:
                        raise RuntimeError(f"{name}: intégration EQ stéréo non prise en charge")
            header.write_text(bound, encoding="utf-8")
            print(f"{name}: {len(sections)} native double biquads, {count} block controls", flush=True)
        entries.append(entry["controls"])
    return entries


def compile_faust(project, controls, faust, lib, out, *, vectorize=True, record=None):
    """Historical direct compiler entry point, using the same preparation and binding path."""
    return compile_prepared(prepare_faust(project, controls), faust, lib, out,
                            vectorize=vectorize, record=record)


def write_header(names, controls, out, defs=()):
    """Dsps.h: one Faust class per SynthDef, a factory and the controls each class really reads."""
    lines = ["#pragma once", "#include <faust/dsp/dsp.h>", "#include <faust/gui/MapUI.h>", "#include <faust/gui/Soundfile.h>",
             "inline Soundfile *defaultsound = nullptr;", "#include <faust/gui/meta.h>"]
    for name in names:
        lines += ["#undef FAUSTCLASS", f'#include "{name}.hpp"']
    lines += ["inline constexpr int defCount=" + str(len(names)) + ";",
              "inline dsp *makeDef(int index)", "{", "    switch (index) {"]
    lines += [f"    case {i}: return new {name}();" for i, name in enumerate(names)]
    lines += ["    default: return nullptr;", "    }", "}"]
    preparation = next((i for i, definition in enumerate(defs) if definition["name"] == "scmixer.file-preparation"), -1)
    lines += ["inline dsp *makeFilePreparation() { return " +
              (f"makeDef({preparation})" if preparation >= 0 else "nullptr") + "; }"]
    for i, used in enumerate(controls):
        lines.append(f"inline constexpr const char *defControls{i}[]=" +
                     "{" + ",".join(json.dumps(c) for c in list(used) + [""]) + "};")
    lines.append("inline constexpr const char *const *defControls[]={" +
                 ",".join(f"defControls{i}" for i in range(len(names))) + "};")
    (out / "Dsps.h").write_text("\n".join(lines) + "\n", encoding="utf-8")


def prepare_dsps(defs, work, sclang, fc, *, played=None, widths=()):
    """Translate the model once; every requested compilation consumes these same inputs."""
    work.mkdir(parents=True, exist_ok=True)
    stages = work / "build/synthdefs"
    stages.mkdir(parents=True, exist_ok=True)
    if any(stages.glob("d*.native.*")):
        raise RuntimeError("Définitions Faust natives déjà matérialisées : utiliser un nouveau dossier de fabrication")
    defs_json = work / "defs.json"
    defs_json.write_text(json.dumps(defs), encoding="utf-8")
    script = work / "portable.scd"
    run("node", ROOT / "engine/tools/portable-sc.mjs", defs_json, script, work / "build/synthdefs", *([played, ",".join(map(str, sorted(set(widths))))] if played else []))
    native = {f"d{i}" for i, d in enumerate(defs) if d.get("faust")}
    translated = [f"d{i}" for i in range(len(defs)) if f"d{i}" not in native]
    if translated or played:
        if not sclang:
            raise ValueError("Ce circuit nécessite SuperCollider (sclang).")
        if translated and fc is None:
            raise ValueError("Ce circuit nécessite FaustCollision.")
        run(sclang, "-l", sclang_config(work), "-D", script, cwd=Path(sclang).parent)
    defaults_by_name = write_metas(work)
    if list(defaults_by_name) != translated:
        raise RuntimeError("sclang n’a pas construit toutes les SynthDefs portables")
    if played and any(not (played / f"s{i}.scsyndef").is_file() for i in range(len(defs))):
        raise RuntimeError("sclang n’a pas construit toutes les SynthDefs jouées")
    # Same interpreter as the build: numpy is installed there (setup-python), not in the MinGW PATH.
    if translated:
        run(sys.executable, HERE / "translate_portable.py", "--project", work, "--no-sclang", cwd=fc)
    gen = work / "build/faust"
    gen.mkdir(parents=True, exist_ok=True)
    for name in native:
        descriptor = json.loads((stages / f"{name}.native.json").read_text(encoding="utf-8"))
        libraries = descriptor.get("libraries", [])
        if libraries not in ([], ["sc.lib", "sctables.lib"]):
            raise ValueError("Bibliothèques Faust natives non admises")
        for library in libraries:
            # Reuse the exact translator libraries already used by the SC definitions.
            if not (gen / library).is_file():
                if fc is None:
                    raise ValueError(f"{library} nécessite FaustCollision.")
                shutil.copyfile(fc / "translator/faust" / library, gen / library)
        defaults_by_name[name] = {p["id"]: p["default"] for p in descriptor["parameters"]}
        (stages / f"{name}.native.dsp").replace(gen / f"{name}.dsp")
    # Definition IDs are the immutable indices of the shared graph.
    return {f"d{i}": defaults_by_name[f"d{i}"] for i in range(len(defs))}


def compile_dsps(defs, plan, out, faust, lib, *, vectorize=True, record=None, faust_options=()):
    names = [entry["name"] for entry in plan]
    controls = compile_prepared(plan, faust, lib, out, vectorize=vectorize, record=record,
                                faust_options=faust_options)
    for entry in plan:
        if not entry.get("descriptor"):
            header = out / f"{entry['name']}.hpp"
            header.write_text(lean.once_per_block(header.read_text(encoding="utf-8")), encoding="utf-8")
    for name, definition in zip(names, defs):
        if definition["name"] == "mx_mix_2":
            header = out / f"{name}.hpp"
            original = header.read_text(encoding="utf-8")
            optimized = re.sub(r"(?<![\w:.])fmaf\(", "mxmix::madd(", original)
            if optimized != original:
                header.write_text('#include "MixArithmetic.h"\n' + optimized, encoding="utf-8")
    write_header(names, controls, out, defs)
    return controls


def generate_dsps(defs, work, out, sclang, faust, lib, fc, *, vectorize=True, played=None, widths=(), record=None):
    """Portable production path: translate and compile the requested SynthDefs once."""
    known = prepare_dsps(defs, work, sclang, fc, played=played, widths=widths)
    return compile_dsps(defs, prepare_faust(work, known), out, faust, lib, vectorize=vectorize, record=record)
