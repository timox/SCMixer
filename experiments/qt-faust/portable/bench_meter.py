"""Linux offline benchmark for removing the unused Meter peak accumulator.

Usage: python3 bench_meter.py --baseline /path/to/old/Graph.h --faust-include /usr/include
The baseline Graph.h must be compatible with current generated graph headers.
Both builds use the same test_graph.py fixture. Seven alternating trials on the same core.
"""
import argparse
import hashlib
import os
from pathlib import Path
import shutil
import statistics
import subprocess
import tempfile

from test_graph import HERE, prepare_fixture


def benchmark(baseline, include, compiler):
    # Both processes inherit the same affinity; a failure is reported rather than silently unpinned.
    cpu = min(os.sched_getaffinity(0))
    os.sched_setaffinity(0, {cpu})
    print(f"CPU {cpu}, 7 trials, 1000000 blocks of 64 samples per trial", flush=True)
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        prepare_fixture(work)
        before = work / "before"
        before.mkdir()
        shutil.copyfile(baseline, before / "Graph.h")
        for name, header in (("before", before), ("after", HERE)):
            exe = work / f"run-{name}"
            subprocess.run(
                [compiler, "-std=c++17", "-O3", "-ffp-contract=off", "-I", header,
                 "-I", work, "-I", HERE, "-I", include, HERE / "bench_meter.cpp", "-o", exe],
                check=True, timeout=240,
            )
            subprocess.run([exe, work / f"{name}.raw"], check=True, timeout=60)
        reference = (work / "before.raw").read_bytes()
        candidate = (work / "after.raw").read_bytes()
        if not reference or reference != candidate:
            raise RuntimeError("The Meter change alters the compared outputs or probe samples")
        print(f"bytes_compared={len(reference)} sha256={hashlib.sha256(reference).hexdigest()}", flush=True)

        timings = {"before": [], "after": []}
        for trial in range(7):
            order = ("before", "after") if trial % 2 == 0 else ("after", "before")
            for name in order:
                output = subprocess.check_output([work / f"run-{name}"], text=True, timeout=60)
                timings[name].append(float(output))
                print(f"{name} trial={trial + 1} us_per_block={output.strip()}", flush=True)
        a, b = (statistics.median(timings[name]) for name in ("before", "after"))
        print(f"median_us_per_block_before={a:.6f} after={b:.6f} gain_pct={(1 - b / a) * 100:.3f}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--baseline", type=Path, required=True, help="Reference Graph.h from before the change")
    parser.add_argument("--faust-include", type=Path, required=True, help="Folder containing faust/dsp/dsp.h")
    parser.add_argument("--compiler", default="g++")
    args = parser.parse_args()
    benchmark(args.baseline.resolve(strict=True), args.faust_include.resolve(strict=True), args.compiler)


if __name__ == "__main__":
    main()
