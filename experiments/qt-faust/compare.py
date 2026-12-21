"""Compare two aligned planar native-endian float32 recordings without adjustment."""
import argparse
from array import array
from math import isfinite, sqrt
from pathlib import Path

frames = 196608
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("reference", type=Path)
parser.add_argument("candidate", type=Path)
args = parser.parse_args()
buffers = []
for path in (args.reference, args.candidate):
    if path.stat().st_size != frames * 4 * 4:
        parser.error(f"{path}: expected four channels of {frames} float32 samples")
    data = array("f")
    with path.open("rb") as file:
        data.fromfile(file, frames * 4)
    if not all(map(isfinite, data)):
        parser.error(f"{path}: non-finite signal")
    buffers.append(data)

for i, label in enumerate(["Master L", "Master R", "Cue L", "Cue R"]):
    a, b = (data[i * frames:(i + 1) * frames] for data in buffers)
    if not any(a) or not any(b):
        parser.error(f"{label}: silent channel")
    delta = [abs(x - y) for x, y in zip(a, b)]
    rms = sqrt(sum(d * d for d in delta) / frames)
    print(f"{label}  max={max(delta):.10g}  RMS={rms:.10g}")

equal = buffers[0].tobytes() == buffers[1].tobytes()
print("Bit-identical" if equal else "Different")
raise SystemExit(0 if equal else 1)
