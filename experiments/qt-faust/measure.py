"""One acquisition in a dedicated Linux JACK graph with no physical connections."""
import argparse
import os
from pathlib import Path
import subprocess
import time

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("target", choices=["native", "translated", "scsynth"])
parser.add_argument("mode", choices=["off", "flat", "vcf", "boost"])
parser.add_argument("prefix")
parser.add_argument("--pid", type=int, help="already configured scsynth in isolated test graph")
args = parser.parse_args()
raw = Path(args.prefix + ".raw")
if raw.exists():
    parser.error("recording exists")
ticks_per_second = os.sysconf("SC_CLK_TCK")


def ticks(pid):
    fields = Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()
    return int(fields[11]) + int(fields[12])


def capture(pid, client):
    with subprocess.Popen(["./drive", client, raw]) as driver:
        time.sleep(4.13)
        start = time.monotonic()
        initial = ticks(pid)
        time.sleep(3.85)
        elapsed_cpu = (ticks(pid) - initial) / ticks_per_second
        elapsed = time.monotonic() - start
        if driver.poll() is not None or driver.wait(timeout=10):
            raise RuntimeError("invalid run, check recording and JACK ports")
        print(args.target, args.mode, f"{100 * elapsed_cpu / elapsed:.3f}% of one core")


if args.target == "scsynth":
    if not args.pid or Path(f"/proc/{args.pid}/comm").read_text().strip() != "scsynth":
        parser.error("provide the benchmark scsynth PID")
    print("SCMixer must already be configured manually for", args.mode, flush=True)
    capture(args.pid, "SCMixer")
else:
    with open(args.prefix + ".txt", "xb") as table:
        with subprocess.Popen(["./" + args.target, args.mode], stdout=subprocess.PIPE) as engine:
            if engine.stdout.readline() != b"ready\n":
                raise RuntimeError("JACK engine failed")
            try:
                capture(engine.pid, "MixBench")
            finally:
                table.write(engine.communicate(timeout=12)[0])
            if engine.returncode:
                raise RuntimeError("incomplete engine run")
