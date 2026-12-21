"""Compare steady-state means, not synchronized instantaneous samples."""
import argparse
import json
import math
from pathlib import Path
from statistics import mean

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("reference", type=Path, help="laneSpectrum events grouped by point")
parser.add_argument("table", type=Path, help="measure.py .txt")
parser.add_argument("points", nargs=6, help="four entries, Master and Cue, in that order")
args = parser.parse_args()
reference = json.loads(args.reference.read_text())
rows = [list(map(float, line.split())) for line in args.table.read_text().splitlines()]
if len(set(args.points)) != 6 or len(rows) != 312 or any(len(row) != 42 for row in rows):
    parser.error("expected six different points and 52 x 42 values each")


def db(x):
    return 20 * math.log10(max(x, 1e-6))  # engine/src/runtime/meter-relay.js


def lufs(power):
    return 10 * math.log10(power) - 0.691


def observed(row):
    if not all(map(math.isfinite, row)) or row[33] or min(row[38:40]) <= 0:
        parser.error("invalid signal or missing stereo level")
    return [*map(db, row[:32]), lufs(row[32]), db(row[34]), row[35], row[36],
            db(row[37]), row[38], row[39], lufs(row[41])]


def expected(event):
    if event["invalidSignal"] or len(event["bands"]) != 31 or len(event["stereoRms"]) != 2 or min(event["stereoRms"]) <= 0:
        parser.error("invalid reference")
    return [*event["bands"], event["peakDb"], event["momentaryLufs"], event["rmsDb"],
            event["dcOffset"], event["correlation"], event["truePeakDbtp"], *event["stereoRms"], event["shortLufs"]]


def means(records):
    values = list(map(mean, zip(*records)))
    if len(values) != 40 or not all(map(math.isfinite, values)):
        parser.error("missing or non-finite measurement")
    return values


print("point maxBandDb peakDb LUFS_M rmsDb offset correlation dBTP rmsL rmsR LUFS_S")
for i, point in enumerate(args.points):
    a = means(map(expected, reference[point]))
    b = means(map(observed, rows[i * 52:(i + 1) * 52]))
    diff = [abs(x - y) for x, y in zip(a, b)]
    print(point, *(f"{v:.6g}" for v in [max(diff[:31]), *diff[31:]]))
