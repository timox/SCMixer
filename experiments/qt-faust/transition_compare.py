"""Compare aligned scsynth and C++ transition renders without time or gain adjustment."""

import argparse
import cmath
import math
import struct
from pathlib import Path

FRAMES = 393216
CHANNELS = 4
BLOCK = 64
MAX_NRT_TAIL = 256
PERIOD = 1024
PHASE_BINS = sorted({*(i * 5 + 2 for i in range(8)), *(i * 11 + 57 for i in range(8)),
                     *(i * 43 + 113 for i in range(8))})


def read(path):
    expected = FRAMES * CHANNELS * 4
    maximum = (FRAMES + MAX_NRT_TAIL) * CHANNELS * 4
    if not expected <= path.stat().st_size <= maximum or path.stat().st_size % (CHANNELS * 4):
        raise ValueError(f"{path}: expected {expected} to {maximum} bytes")
    values = [value[0] for value in struct.iter_unpack("<f", path.read_bytes())]
    values = values[:FRAMES * CHANNELS]
    if not all(map(math.isfinite, values)):
        raise ValueError(f"{path}: non-finite sample")
    channels = [values[index::CHANNELS] for index in range(CHANNELS)]
    if not all(any(channel) for channel in channels):
        raise ValueError(f"{path}: silent channel")
    return channels


def plan_frames(path):
    frames = []
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if line and not line.startswith("#"):
            frame = int(line.split()[0])
            if not frames or frame != frames[-1]:
                frames.append(frame)
    if not frames:
        raise ValueError(f"{path}: no transitions")
    return frames


def rms(values):
    return math.sqrt(math.fsum(value * value for value in values) / len(values))


def percentile(values, proportion):
    ordered = sorted(values)
    return ordered[min(len(ordered) - 1, int(proportion * len(ordered)))]


def click_residual(signal, frame):
    observed = signal[frame] - signal[frame - 1]
    history = [signal[frame - PERIOD * cycle] - signal[frame - PERIOD * cycle - 1] for cycle in range(1, 9)]
    return abs(observed - sorted(history)[len(history) // 2])


def coefficient(signal, start, length, bin_index):
    step = cmath.exp(-2j * math.pi * bin_index / PERIOD)
    rotation = 1 + 0j
    result = 0j
    for value in signal[start:start + length]:
        result += value * rotation
        rotation *= step
    return result / length


def wrapped_degrees(value):
    return abs(math.degrees(math.atan2(math.sin(value), math.cos(value))))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reference", type=Path)
    parser.add_argument("candidate", type=Path)
    parser.add_argument("plan", type=Path)
    parser.add_argument("--max-abs", type=float, default=2e-5)
    parser.add_argument("--max-rms", type=float, default=2e-6)
    parser.add_argument("--max-diff", type=float, default=2e-5)
    parser.add_argument("--max-phase-deg", type=float, default=0.05)
    parser.add_argument("--max-gain-db", type=float, default=0.005)
    args = parser.parse_args()
    reference, candidate = read(args.reference), read(args.candidate)
    events = plan_frames(args.plan)
    differences = [candidate[ch][i] - reference[ch][i] for ch in range(CHANNELS) for i in range(FRAMES)]
    maximum = max(map(abs, differences))
    error_rms = rms(differences)
    reference_rms = rms([value for channel in reference for value in channel])
    snr = math.inf if not error_rms else 20 * math.log10(reference_rms / error_rms)
    print(f"numeric max_abs={maximum:.10g} rms={error_rms:.10g} snr_db={snr:.6g}")

    derivative_error = 0.0
    click_error = 0.0
    for frame in events:
        reference_click = max(click_residual(channel, frame) for channel in reference)
        candidate_click = max(click_residual(channel, frame) for channel in candidate)
        click_error = max(click_error, abs(candidate_click - reference_click))
        local = []
        for channel in range(CHANNELS):
            for sample in range(frame - 64, frame + 64):
                ref_delta = reference[channel][sample] - reference[channel][sample - 1]
                candidate_delta = candidate[channel][sample] - candidate[channel][sample - 1]
                local.append(abs(candidate_delta - ref_delta))
        derivative_error = max(derivative_error, max(local))
        baseline = percentile([abs(reference[0][i] - reference[0][i - 1])
                               for i in range(frame - PERIOD, frame)], 0.99)
        ratio = reference_click / max(baseline, 1e-20)
        print(f"continuity frame={frame} ref_click={reference_click:.10g} "
              f"cpp_click={candidate_click:.10g} ref_click_over_p99={ratio:.6g} "
              f"max_diff_error={max(local):.10g}")

    phase_error = 0.0
    gain_error = 0.0
    boundaries = [0, *events, FRAMES]
    for segment, (begin, end) in enumerate(zip(boundaries, boundaries[1:])):
        length = min(8192, end - begin - 4096)
        if length < PERIOD:
            continue
        length -= length % PERIOD
        start = end - length - 1024
        segment_phase = 0.0
        segment_gain = 0.0
        compared = 0
        for channel in range(CHANNELS):
            for bin_index in PHASE_BINS:
                expected = coefficient(reference[channel], start, length, bin_index)
                observed = coefficient(candidate[channel], start, length, bin_index)
                if abs(expected) < 1e-8:
                    continue
                compared += 1
                segment_phase = max(segment_phase, wrapped_degrees(cmath.phase(observed) - cmath.phase(expected)))
                segment_gain = max(segment_gain, abs(20 * math.log10(max(abs(observed), 1e-20) / abs(expected))))
        if not compared:
            raise ValueError(f"segment {segment}: no measurable phase bin")
        phase_error = max(phase_error, segment_phase)
        gain_error = max(gain_error, segment_gain)
        print(f"phase segment={segment} bins={compared} max_phase_deg={segment_phase:.10g} "
              f"max_gain_db={segment_gain:.10g}")

    checks = {
        "max_abs": (maximum, args.max_abs),
        "rms": (error_rms, args.max_rms),
        "continuity_derivative": (derivative_error, args.max_diff),
        "continuity_click": (click_error, args.max_diff),
        "phase_deg": (phase_error, args.max_phase_deg),
        "gain_db": (gain_error, args.max_gain_db),
    }
    failed = [name for name, (value, limit) in checks.items() if not math.isfinite(value) or value > limit]
    for name, (value, limit) in checks.items():
        print(f"check {name} value={value:.10g} limit={limit:.10g} {'FAIL' if name in failed else 'PASS'}")
    raise SystemExit(1 if failed else 0)


if __name__ == "__main__":
    main()
