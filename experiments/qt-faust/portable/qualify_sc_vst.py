"""Probe the upstream SC-VST bank with the existing FaustCollision translator.

This is an offline compatibility test, not a catalogue generator or an admission
decision. The SC-VST direct compiler and original effect files are used unchanged.
"""
import argparse
import json
import math
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


from faust_ui import verify_faust_ui
from compile_options import faust_environment, faust_precision


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--campaign", type=Path, help="Replay the exact sources and compiler settings in an audit")
    parser.add_argument("--bank", choices=("Acid", "Direct"), default="Acid")
    parser.add_argument("--sc-vst", required=True, type=Path)
    parser.add_argument("--faustcollision", required=True, type=Path)
    parser.add_argument("--sclang", default="sclang")
    parser.add_argument("--sclang-config", type=Path)
    parser.add_argument("--bind-direct", type=Path, metavar="OUTPUT_DIR",
                        help="bind the known direct ABI and compile translated Faust into a new directory")
    parser.add_argument("--faust", default="faust")
    parser.add_argument("--cxx", default="c++")
    args = parser.parse_args()
    sc_vst = args.sc_vst.resolve()
    compiler = sc_vst / "direct/compile.scd"
    bank = sorted((sc_vst / "examples/direct").glob(f"{args.bank} - *.scd"))
    if not compiler.is_file() or not bank:
        parser.error("SC-VST checkout must contain the direct compiler and selected bank")
    settings = {}
    if args.campaign:
        campaign = json.loads(args.campaign.read_text(encoding="utf-8"))
        settings = {row["source"]: row for row in campaign["results"]}
        selected = settings.keys() | campaign.get("untranslated", {}).keys()
        bank = [f for f in bank if f.relative_to(sc_vst).as_posix() in selected]
        if not bank or len(bank) != len(selected):
            parser.error("Incomplete bank or incompatible campaign")
    translator = args.faustcollision.resolve()
    if not (translator / "translator/codegen.py").is_file():
        parser.error("FaustCollision checkout required")
    sys.path.insert(0, str(translator))
    from translator import codegen, scsyndef
    from bind_direct import bind_direct, direct_table, direct_program, rounded_controls

    command = [args.sclang, "-D"]
    if args.sclang_config:
        command += ["-l", str(args.sclang_config.resolve())]
    command += [str(compiler)]
    output = args.bind_direct.resolve() if args.bind_direct else None
    if output:
        from translate_portable import portable_table
        table = direct_table(portable_table())
    else:
        table = codegen.load_table()
    if output:
        output.mkdir(parents=True, exist_ok=False)
        presets = output / "presets"
        # Use the original installer (including its physical-to-normalized defaults),
        # then the original preset decoder and declaration parser below.
        subprocess.run([sys.executable, str(sc_vst / "install-examples.py"), str(presets)],
                       env={**os.environ, "LOCALAPPDATA": str(output)}, check=True,
                       stdout=sys.stderr, timeout=60)
        helper = output / ("preset-metadata.exe" if os.name == "nt" else "preset-metadata")
        subprocess.run([args.cxx, "-std=c++20", "-I", str(sc_vst),
                        str(Path(__file__).with_name("sc_vst_preset_metadata.cpp")), "-o", str(helper)],
                       check=True, timeout=60)
        lib = translator / "translator/faust"
        for name in ("sc.lib", "sctables.lib"):
            shutil.copyfile(lib / name, output / name)
    results = []
    for source in bank:
        result = {"source": source.relative_to(sc_vst).as_posix()}
        with tempfile.TemporaryDirectory(prefix="sc-vst-qualification-") as directory:
            work = Path(directory)
            shutil.copyfile(source, work / "effect.scd")
            # SC-VST direct ABI: sixteen macros, then the three transport values.
            proc = subprocess.run([*command, str(work), "16"],
                                  capture_output=True, text=True, timeout=60)
            compiled = work / "timoxDirect.scsyndef"
            if proc.returncode or not compiled.is_file():
                error = work / "error.txt"
                result["compileError"] = (error.read_text() if error.exists()
                                          else proc.stderr or proc.stdout)
            else:
                definition = scsyndef.load(compiled)
                # Record the upstream translator's own exclusion reasons, including
                # any FFT operations masked by an earlier bus translation failure.
                result["excludedUGens"] = {
                    name: reason for name in sorted({u.cls for u in definition.ugens})
                    if (reason := codegen.excluded_reason(name)) is not None
                }
                result["controlBusReads"] = [
                    u.inputs[0].value for u in definition.ugens
                    if u.cls == "In" and u.rate == "kr"
                    and isinstance(u.inputs[0], scsyndef.Const)
                ]
                try:
                    if not output:
                        codegen.translate(definition, {}, table)
                    else:
                        fields = subprocess.check_output(
                            [helper, presets / ("fx-" + source.stem + ".scfx")],
                            text=True, timeout=60).splitlines()
                        specs, unnamed = {}, set()
                        for i, line in enumerate(fields):
                            name, lo, hi, value = line.split("\t")
                            if not name:
                                name = f"unusedMacro{i+1}"
                                unnamed.add(name)
                            lo, hi, value = map(float, (lo, hi, value))
                            if name in specs or not all(map(math.isfinite, (lo, hi, value))) or not lo <= value <= hi or lo >= hi:
                                raise ValueError(f"{source.name}: invalid slot {i}")
                            specs[name] = dict(min=lo, max=hi, default=value, warp="lin")
                        (output / (source.stem + ".scsyndef")).write_bytes(compiled.read_bytes())
                        result["macroSlots"] = [dict(id=name, **spec) for name, spec in specs.items()]
                        bound, metadata = bind_direct(definition, scsyndef, specs, with_transport=args.bank == "Acid")
                        translation = codegen.translate(bound, metadata, table)
                        if (translation.inputs, translation.outputs) != (2, 2):
                            raise ValueError("Expected stereo inputs and outputs")
                        if unnamed & translation.controls.keys():
                            raise ValueError("Translated graph uses an unnamed macro")
                        result["translated"] = list(translation.controls)
                        result["comparison"] = {"metric": translation.compare, "tolerance": translation.tol}
                        dsp = output / (source.stem + ".dsp")
                        program = direct_program(translation.code, source.stem)
                        profile = settings.get(result["source"], {})
                        if faust_precision(profile) == "-double":
                            program = rounded_controls(program, source.stem)
                        dsp.write_bytes(program.encode("utf-8"))
                        if "faustOpt" in profile:
                            result["faustOpt"] = profile["faustOpt"]
                        build = subprocess.run([args.faust, "-I", str(output), "-lang", "cpp",
                                                faust_precision(profile), "-ftz", "2", "-json", dsp.name,
                                                "-o", dsp.with_suffix(".hpp").name],
                                               env=faust_environment(result.get("faustOpt")),
                                               cwd=output, capture_output=True, text=True, timeout=120)
                        if build.returncode:
                            result["faustError"] = build.stderr
                        else:
                            info = json.loads(dsp.with_suffix(".dsp.json").read_text())
                            verify_faust_ui(info, translation.inputs, translation.outputs, translation.controls)
                            result["faustCompiled"] = True
                            if "precision" in profile:
                                result["precision"] = profile["precision"]
                except (codegen.TranslationError, ValueError) as error:
                    result["translationError"] = str(error)
        results.append(result)
    print(json.dumps(results, ensure_ascii=False, indent=2))
    return int(any("compileError" in row or "translationError" in row or "faustError" in row for row in results))


if __name__ == "__main__":
    sys.exit(main())
