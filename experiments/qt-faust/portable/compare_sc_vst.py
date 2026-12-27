"""Offline stereo fidelity probe for the compiled SC-VST direct adapter.

Uses the original SynthDef and the upstream FaustCollision renderer architecture
and comparison metrics. No runtime DSP or catalogue changes.
"""
import argparse
import json
from pathlib import Path
import subprocess
import sys

import numpy as np
from scipy.io import wavfile


def run(cmd, **kwargs):
    proc = subprocess.run([str(x) for x in cmd], capture_output=True, text=True,
                          timeout=180, **kwargs)
    if proc.returncode:
        raise RuntimeError(f"{cmd[0]} exited {proc.returncode}: {proc.stdout[-1000:]} {proc.stderr[-1000:]}")
    return proc


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--generated", type=Path, required=True)
    parser.add_argument("--report", type=Path, required=True)
    parser.add_argument("--output", type=Path, help="new directory for comparison artifacts")
    parser.add_argument("--faustcollision", type=Path, required=True)
    parser.add_argument("--faust", default="faust")
    parser.add_argument("--faust-include", type=Path, required=True)
    parser.add_argument("--cxx", default="c++")
    parser.add_argument("--sclang", default="sclang")
    parser.add_argument("--sclang-config", type=Path)
    parser.add_argument("--scsynth", default="scsynth")
    parser.add_argument("--sc-plugins", type=Path)
    args = parser.parse_args()
    generated = args.generated.resolve()
    upstream = args.faustcollision.resolve()
    sys.path.insert(0, str(upstream))
    from tests import compare

    rows = json.loads(args.report.read_text())
    out = args.output.resolve() if args.output else generated / "fidelity"
    out.mkdir(exist_ok=False)
    # Independent deterministic stereo probe: different tones/noise in each input.
    n = 96000  # 2 seconds, a whole number of 64-sample control blocks
    t = np.arange(n) / 48000
    rng = np.random.default_rng(42)
    x = np.column_stack((0.2 * np.sin(2*np.pi*83*t), 0.15 * np.sin(2*np.pi*127*t)))
    x += rng.normal(0, 0.015, x.shape)
    x = x.astype(np.float32)
    wavfile.write(out / "input.wav", 48000, x)
    x.T.tofile(out / "input.f32")
    command = [args.sclang, "-D"]
    if args.sclang_config:
        command += ["-l", args.sclang_config.resolve()]
    command += [Path(__file__).with_name("render_direct_reference.scd").resolve()]
    results = []
    for row in rows:
        if not row.get("faustCompiled"):
            continue
        name = Path(row["source"]).stem
        test = out / name
        test.mkdir()
        result = {"source": row["source"], "comparison": row["comparison"], "scenarios": {}}
        try:
            # Use FaustCollision's existing architecture, not a local audio implementation.
            cpp = test / "render.cpp"
            exe = test / "render"
            run([args.faust, "-I", generated, "-single", "-ftz", "2",
                 "-a", upstream / "tests/arch_render.cpp", generated / (name + ".dsp"), "-o", cpp])
            run([args.cxx, "-O2", "-std=c++17", "-I", args.faust_include.resolve(), cpp, "-o", exe])
            for scenario, host in (("free", [0, 0, 0]), ("positioned", [140, 0.125, 1])):
                score = test / (scenario + ".osc")
                ref = test / (scenario + "-sc.wav")
                actual = test / (scenario + "-faust.f32")
                run([*command, generated / (name + ".scsyndef"), score, n/48000,
                     *row["macroDefaults"], *host])
                sc = [args.scsynth, "-N", score, out / "input.wav", ref, 48000, "WAV",
                      "float", "-i", 2, "-o", 2, "-z", 64, "-w", 1024, "-m", 131072]
                if args.sc_plugins:
                    sc += ["-U", args.sc_plugins.resolve()]
                rendered = run(sc)
                if any(word in rendered.stdout + rendered.stderr for word in ("FAILURE", "ERROR", "exceeded")):
                    raise RuntimeError(f"scsynth failed: {rendered.stdout[-1000:]}")
                run([exe, out / "input.f32", actual, n, *(
                    f"{control}={value}" for control, value in zip(
                        ("hostBpm", "hostPhase", "hostPositioned"), host)
                    if control in row["translated"])])
                sr, a = wavfile.read(ref)
                b = np.fromfile(actual, dtype=np.float32).reshape(2, n).T
                if sr != 48000 or a.shape[0] < n or a.shape[1:] != (2,) or not np.isfinite(a).all() or not np.isfinite(b).all():
                    raise RuntimeError("Invalid reference or Faust render")
                metric, tol = row["comparison"]["metric"], row["comparison"]["tolerance"]
                value = compare.score(metric, a[:n], b)
                result["scenarios"][scenario] = {"score": value if np.isfinite(value) else None, "pass": bool(np.isfinite(value) and value <= tol)}
        except (RuntimeError, ValueError, subprocess.TimeoutExpired) as error:
            result["error"] = str(error)
        results.append(result)
        print(json.dumps(result), file=sys.stderr, flush=True)
    print(json.dumps(results, indent=2))
    return int(not results or any("error" in row or not all(s["pass"] for s in row["scenarios"].values()) for row in results))


if __name__ == "__main__":
    sys.exit(main())
