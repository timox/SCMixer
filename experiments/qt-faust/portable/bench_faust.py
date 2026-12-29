"""Experimental search on the actual compiled Faust graph; no driver, probes, UI or profile qualification."""
import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import spectral_fft
import platform
import statistics
import subprocess

import numpy as np

from bench import RATE, BLOCK, SEED, prepare_input
from compile_options import faust_libraries, new_record, record_generated, run_native, sha256, write_record
from graph_data import OP_KINDS, write_graph_data
from lean import narrow
from portable_defs import HERE, prepare_dsps, prepare_faust, compile_dsps, run
from profile_data import generate, probe_points

# Scalar options proposed by Faust 2.95.5 tools/benchmark/faustbench.cpp.
# No vector mode: native_biquads/eq_controls require the scalar loop.
CANDIDATES = {
    "reference": [],
    "mcd0": ["-scal", "-mcd", "0"],
    "mcd8": ["-scal", "-mcd", "8"],
    "mcd32": ["-scal", "-mcd", "32"],
    "mcd0-dlt32": ["-scal", "-mcd", "0", "-dlt", "32"],
}
CPU = {"x64": ["-march=x86-64"], "fma": ["-mfma"],
       "avx2": ["-mfma", "-mavx2", "-mprefer-vector-width=256"]}
WARMUP = 750
BLOCKS = 4500
SECONDS = (WARMUP + BLOCKS) * BLOCK // RATE


def save_json(path, data):
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def motion_plan(tables, path):
    """Use the generator's own operation and control indices, not DJ-specific indices."""
    changes = []
    def add(op, index, changed):
        name, saved = tables["values"][index]
        if changed != saved:
            changes.extend([(WARMUP + 750, op, name, changed), (WARMUP + 2250, op, name, saved)])

    for op, row in enumerate(tables["ops"]):
        if row["kind"] == OP_KINDS["Mix"]:
            add(op, row["a"], 0 if tables["values"][row["a"]][1] else 1)
    # Exercise one actual continuous DSP parameter per operation, within its declared range.
    seen = set()
    for control in tables["controls"]:
        op, index = control["op"], control["value"]
        if op in seen or control.get("type") == "boolean":
            continue
        lo, hi = control.get("min"), control.get("max")
        if lo is None or hi is None or not lo < hi:
            continue
        saved = tables["values"][index][1]
        if not lo <= saved <= hi:
            continue
        changed = lo + .5 * (hi - lo)
        if changed == saved:
            changed = lo + .25 * (hi - lo)
        add(op, index, changed)
        seen.add(op)
    if not changes:
        raise ValueError("Aucune transition de paramètre applicable au graphe")
    path.write_text("".join(f"{tick} {op} {name} {value:.9g}\n"
                            for tick, op, name, value in sorted(changes)), encoding="utf-8")


def summary(times):
    ordered = sorted(times)
    def p(value):
        return ordered[math.ceil(value * len(ordered)) - 1]
    return dict(blocks=len(times), meanNs=statistics.mean(times), p50Ns=p(.5), p99Ns=p(.99),
                p999Ns=p(.999), maxNs=ordered[-1], overBudget=sum(t > BLOCK * 1e9 / RATE for t in times))


def main(args):
    out = args.output.resolve()
    out.mkdir(parents=True)
    tools = json.loads(args.tools.read_bytes())
    original = args.model.read_bytes()
    graph = generate(original.decode("utf-8-sig"), out, args.model_name, require_export=not args.reference)
    layout = json.loads((out / "model.json").read_bytes())["layout"]
    controlled = bool(layout.get("interface", {}).get("control", {}).get("engines"))
    file_source = any("file" in lane for lane in graph["lanes"])
    inputs = sum(len(lane.get("inputs", [])) for lane in graph["lanes"] if lane["kind"] == "source")
    report = dict(format="scmixer.benchmark.faust-options.v1", scope="experimental-faust-graph-no-probes",
                  modelSourceSha256=hashlib.sha256(original).hexdigest(), modelSha256=sha256(out/"model.json"),
                  sourceCommit=args.source_commit,
                  benchmarkSources={n: sha256(HERE/n) for n in ("bench_faust.py", "Headless.cpp", "portable_defs.py", "bench.py")},
                  activeEngine="SuperCollider" if controlled or file_source else "Faust",
                  qualification=None, host=platform.platform(), cpu=args.cpu, hostProcessor=args.host_processor,
                  sampleRate=RATE, blockFrames=BLOCK, warmupBlocks=WARMUP, blocks=BLOCKS,
                  trials=args.trials, seed=SEED, candidates={})
    if file_source or not inputs:
        reason = ("Source fichier : le graphe Faust actuel ne lit pas ce signal ; mesure refusée"
                  if file_source else "Pas d'entrée physique dans le graphe Faust")
        report.update(status="blocked", reason=reason)
        save_json(out/"report.json", report)
        raise ValueError(reason)
    graph = narrow(graph)
    work = out / "translation"
    fc = args.fc.resolve()
    plan = prepare_faust(work, prepare_dsps(graph["defs"], work, tools["sclang"], fc))
    prepare_input(SECONDS, inputs, out / "input.wav")
    report["inputSha256"] = sha256(out/"input.wav")
    common = new_record(out / "model.json", args.target, tools["faust"], "g++", fc)
    common.update(engine="Faust", scope=report["scope"])
    common["faustLibraries"] = faust_libraries(work / "build/faust")
    table = write_graph_data(graph, [entry["controls"] for entry in plan], out, probe_points(graph, layout))
    motion_plan(table, out / "changes.txt")
    report["changesSha256"] = sha256(out / "changes.txt")
    executables = {}
    for name, options in CANDIDATES.items():
        candidate = out / name
        candidate.mkdir()
        record = dict(common, faust=[], generated={}, native=[])
        compile_dsps(graph["defs"], plan, candidate, tools["faust"], tools["lib"],
                     faust_options=options, record=record)
        record_generated(record, [out/"GraphData.h", candidate/"Dsps.h", *sorted(candidate.glob("d*.hpp"))])
        exe = candidate / ("headless.exe" if os.name == "nt" else "headless")
        run_native(record, run, ["g++", "-std=c++17", "-O3", "-ffp-contract=off", *CPU[args.cpu],
                                "-I", candidate, "-I", out, "-I", HERE, "-I", tools["include"],
                                HERE/"Headless.cpp", *spectral_fft.flags(candidate), "-o", exe], "headless-graph")
        manifest = write_record(record, candidate / "compile-options.json")
        executables[name] = exe
        report["candidates"][name] = dict(faustOptions=options, compileOptionsSha256=manifest,
                                          executableSha256=sha256(exe), cases={})
    for scenario in ("full", "motion"):
        reference = None
        for trial in range(args.trials):
            # One runner for each model, alternate order to distribute host jitter.
            order = list(CANDIDATES)
            order = order[trial % len(order):] + order[:trial % len(order)]
            for name in order:
                subprocess.run([executables[name], scenario, "--measure"], cwd=out, check=True, timeout=120)
                raw = out / "portable.raw"
                signal = np.fromfile(raw, dtype="<f4")
                if len(signal) != (WARMUP + BLOCKS) * BLOCK * table["outputs"] or not np.isfinite(signal).all():
                    raise ValueError(f"{name}/{scenario}: rendu incomplet ou non fini")
                if not np.any(signal):
                    raise ValueError(f"{name}/{scenario}: rendu muet")
                digest = hashlib.sha256(signal).hexdigest()
                if name == "reference" and reference is None:
                    reference = digest
                times = [int(x) for x in (out / "block-times-ns.txt").read_text().splitlines()]
                if len(times) != WARMUP + BLOCKS or min(times) < 0:
                    raise ValueError(f"{name}/{scenario}: durées invalides")
                data = report["candidates"][name]["cases"].setdefault(scenario, [])
                measured = times[WARMUP:]
                stats = summary(measured)
                data.append(dict(trial=trial, outputSha256=digest, identicalToReference=digest == reference,
                                 blockTimesNs=measured, **stats))
                print(args.model_name, scenario, trial, name, stats, flush=True)
        save_json(out/"report.json", report)
    # Rank only candidates bit-identical to reference under both scenarios, on this host.
    ranking = []
    for name, item in report["candidates"].items():
        cases = [trial for runs in item["cases"].values() for trial in runs]
        if all(c["identicalToReference"] for c in cases):
            ranking.append(dict(candidate=name, **summary([t for c in cases for t in c["blockTimesNs"]])))
    ranking.sort(key=lambda c: (c["overBudget"], c["p99Ns"], c["meanNs"]))
    report["ranking"] = ranking
    report["status"] = "numeric-difference" if len(ranking) != len(CANDIDATES) else "measured"
    save_json(out/"report.json", report)
    print("RANKING", json.dumps(ranking), flush=True)
    if report["status"] != "measured":
        raise ValueError("Au moins un candidat diffère numériquement de la référence")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", type=Path, required=True)
    parser.add_argument("--model-name", required=True)
    parser.add_argument("--reference", action="store_true", help="Internal reference fixture, not a published export")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--tools", type=Path, required=True)
    parser.add_argument("--fc", type=Path, required=True)
    parser.add_argument("--source-commit", required=True)
    parser.add_argument("--target", required=True)
    parser.add_argument("--host-processor", required=True)
    parser.add_argument("--cpu", choices=CPU, required=True)
    parser.add_argument("--trials", type=int, default=3)
    args = parser.parse_args()
    if args.trials < 1:
        parser.error("--trials must be positive")
    main(args)
