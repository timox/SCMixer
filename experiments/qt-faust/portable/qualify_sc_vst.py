"""Probe the upstream SC-VST Acid bank with the existing FaustCollision translator.

This is an offline compatibility test, not a catalogue generator or an admission
decision. The SC-VST direct compiler and original effect files are used unchanged.
"""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sc-vst", required=True, type=Path)
    parser.add_argument("--faustcollision", required=True, type=Path)
    parser.add_argument("--sclang", default="sclang")
    parser.add_argument("--sclang-config", type=Path)
    args = parser.parse_args()
    sc_vst = args.sc_vst.resolve()
    compiler = sc_vst / "direct/compile.scd"
    bank = sorted((sc_vst / "examples/direct").glob("Acid - *.scd"))
    if not compiler.is_file() or not bank:
        parser.error("SC-VST checkout must contain the direct compiler and Acid bank")
    translator = args.faustcollision.resolve()
    if not (translator / "translator/codegen.py").is_file():
        parser.error("FaustCollision checkout required")
    sys.path.insert(0, str(translator))
    from translator import codegen, scsyndef

    command = [args.sclang, "-D"]
    if args.sclang_config:
        command += ["-l", str(args.sclang_config.resolve())]
    command += [str(compiler)]
    table = codegen.load_table()
    results = []
    for source in bank:
        result = {"source": str(source.relative_to(sc_vst))}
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
                    codegen.translate(definition, {}, table)
                except codegen.TranslationError as error:
                    result["translationError"] = str(error)
        results.append(result)
    print(json.dumps(results, ensure_ascii=False, indent=2))
    return int(any("compileError" in row or "translationError" in row for row in results))


if __name__ == "__main__":
    sys.exit(main())
