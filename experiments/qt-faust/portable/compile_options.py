"""One record of the compilers actually run for a portable model.

This records a build, not a qualification or a profile selected at runtime.
The benchmark protocol can qualify the exact record later; normal builds do not.
"""
import hashlib
import json
import os
from pathlib import Path
import subprocess


def sha256(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def faust_libraries(directory):
    """Only materialized compiler inputs belong to the standalone bundle."""
    return {path.name: sha256(path) for path in sorted(directory.glob("*.lib"))}


def version(*command):
    result = subprocess.run([str(arg) for arg in command], check=True, timeout=30,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            encoding="utf-8").stdout.strip()
    if not result:
        raise RuntimeError(f"Version absente : {command[0]}")
    return result


def new_record(model_path, target, faust, cxx, translator):
    return dict(format="scmixer.compile-options.v1", modelSha256=sha256(model_path), target=target,
                toolchain=dict(faustVersion=version(faust, "--version"), **({"cxxVersion": version(cxx, "--version")} if cxx is not None else {}),
                               faustCollisionCommit=version("git", "-C", translator, "rev-parse", "HEAD")),
                qualification=None, faust=[], generated={}, native=[])


def run_faust(record, runner, argv, source, *, cwd, environment=None):
    # Compiler options must originate in the prepared definition/profile, never in the caller's shell.
    if "FAUST_OPT" in os.environ:
        raise ValueError("FAUST_OPT ambiant interdit : les options sont définies par la fabrication")
    environment = environment or {}
    # The source is the one actually passed to Faust, not its untranslated or
    # pre-rewrite ancestor. Capture the bytes before compilation. Never record
    # a failed invocation as a completed compilation.
    if record is not None:
        entry = dict(argv=[str(arg) for arg in argv], source=Path(source).name, sourceSha256=sha256(source),
                     cwd=str(cwd))
        if environment:
            entry["environment"] = environment
    runner(*argv, cwd=cwd, env={**os.environ, **environment})
    if record is not None:
        record["faust"].append(entry)


def run_native(record, runner, argv, target, **kwargs):
    runner(*argv, **kwargs)
    record["native"].append(dict(target=target, argv=[str(arg) for arg in argv], cwd=str(kwargs.get("cwd", Path.cwd()))))


def record_generated(record, paths):
    """Record the final C++ inputs once, after all Faust code transformations."""
    if record["generated"]:
        raise ValueError("Sources générées déjà enregistrées")
    paths = [Path(path) for path in paths]
    if len({path.name for path in paths}) != len(paths):
        raise ValueError("Noms de sources générées dupliqués")
    record["generated"] = {path.name: sha256(path) for path in paths}


def write_record(record, path):
    data = (json.dumps(record, indent=2, ensure_ascii=False) + "\n").encode("utf-8")
    Path(path).write_bytes(data)
    return hashlib.sha256(data).hexdigest()


def model_options(path, supplied):
    """Read the selected model's measured flags and check their recorded provenance."""
    data = json.loads(Path(path).read_bytes())
    original = supplied.encode("utf-8").replace(b"\r\n", b"\n")
    if data["modelSourceSha256"] != hashlib.sha256(original).hexdigest():
        raise ValueError("compile-options.json ne correspond pas au modèle")
    profile = data["targets"].get("windows-x64-fma")
    if not profile:
        raise ValueError("Options de compilation absentes pour windows-x64-fma")
    for field in ("faustOptions", "cxxFlags"):
        if not isinstance(profile.get(field), list) or not all(isinstance(arg, str) for arg in profile[field]):
            raise ValueError(f"Options invalides : {field}")
    for field, length in (("sourceCommit", 40), ("manifestSha256", 64), ("modelSha256", 64)):
        value = profile.get(field)
        if not isinstance(value, str) or len(value) != length or any(c not in "0123456789abcdef" for c in value):
            raise ValueError(f"Identité de mesure absente ou invalide : {field}")
    measured = profile.get("measurement")
    if (not isinstance(measured, dict) or measured.get("candidate") != profile.get("candidate")
            or not isinstance(measured.get("blocks"), int) or measured["blocks"] <= 0):
        raise ValueError("Mesure du candidat absente ou incohérente")
    sources = profile.get("benchmarkSources")
    names = ("bench_faust.py", "Headless.cpp", "portable_defs.py", "bench.py")
    if not isinstance(sources, dict) or set(sources) != set(names):
        raise ValueError("Identité des sources du banc absente")
    for name in names:
        if sources[name] != sha256(Path(__file__).with_name(name)):
            raise ValueError(f"Source du générateur ou du banc modifiée : {name}")
    if not profile.get("faustInvocations") or not profile.get("generated") or not profile.get("toolchain"):
        raise ValueError("Preuve de compilation incomplète")
    return profile


def validate_model_compilation(profile, record, plan):
    """Compare the actual model, tools and prepared DSPs before the first Faust invocation."""
    if profile["modelSha256"] != record["modelSha256"]:
        raise ValueError("Modèle généré différent du modèle mesuré")
    if profile["toolchain"] != record["toolchain"]:
        raise ValueError("Chaîne de compilation différente de celle mesurée")
    actual = []
    for entry in plan:
        actual.extend((path.name, sha256(path), precision, {})
                      for path, precision, _ in entry.get("kernels", ()))
        actual.extend((path.name, sha256(path), faust_precision(entry.get("descriptor")), entry.get("environment", {}))
                      for path in (entry["ctrl"], entry["dsp"]) if path is not None)
    expected = [(entry["source"], entry["sourceSha256"],
                 "-double" if "-double" in entry.get("argv", []) else "-single", entry.get("environment", {}))
                for entry in profile["faustInvocations"]]
    if actual != expected:
        raise ValueError("Sources Faust effectives différentes de celles mesurées")


def faust_precision(descriptor):
    precision = (descriptor or {}).get("precision", "single")
    if precision not in ("single", "double"):
        raise ValueError("Précision Faust inconnue")
    return "-double" if (descriptor or {}).get("resources") else "-" + precision
