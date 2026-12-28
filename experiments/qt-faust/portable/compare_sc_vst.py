"""Offline stereo fidelity probe for the compiled SC-VST direct adapter.

Uses the original SynthDef and the upstream FaustCollision renderer architecture
and comparison metrics. No runtime DSP or catalogue changes.
"""
import argparse
import json
from pathlib import Path
import subprocess
import sys

from compile_options import faust_environment, faust_precision

import numpy as np
from scipy.io import wavfile


def run(cmd, **kwargs):
    proc = subprocess.run([str(x) for x in cmd], capture_output=True, text=True,
                          timeout=180, **kwargs)
    if proc.returncode:
        raise RuntimeError(f"{cmd[0]} exited {proc.returncode}: {proc.stdout[-1000:]} {proc.stderr[-1000:]}")
    return proc


def schedule_architecture(upstream, path, sample_rate=48000):
    """Extend the upstream offline renderer only at its control and block boundaries.

    No alternate DSP, I/O loop or compiler: fail if the pinned architecture changes.
    Static scenarios use the same path with no phase schedule.
    """
    code = upstream.read_text(encoding="utf-8")
    changes = {
        "    d.init(48000);": f"    d.init({sample_rate});",
        "    for (int a = 4; a < argc; a++) {": """    FILE* schedule = nullptr;
    std::vector<FAUSTFLOAT*> zones;
    int firstControl = 4;
    if (argc >= 6 && std::string(argv[4]) == "--schedule-file") {
        schedule = std::fopen(argv[5], "r");
        int count;
        if (!schedule || std::fscanf(schedule, "%d", &count) != 1 || count < 1 || count > 19)
            return 7;
        for (int c = 0; c < count; ++c) {
            int slot;
            char label[128];
            float unusedMin, unusedMax; // metadata kept for reproducible evidence
            if (std::fscanf(schedule, "%d %127s %f %f", &slot, label, &unusedMin, &unusedMax) != 4)
                return 7;
            auto* zone = ui.getParamZone(label);
            if (!zone) return 7;
            zones.push_back(zone);
        }
        firstControl = 6;
    }
    for (int a = firstControl; a < argc; a++) {""",
        "    for (long i = 0; i < n; i += 64) {": """    for (long i = 0; i < n; i += 64) {
        for (auto* zone : zones) {
            float value;
            if (std::fscanf(schedule, "%f", &value) != 1) return 8;
            *zone = value;
        }""",
        '    FILE* f = std::fopen(argv[2], "wb");': """    if (schedule) {
        float extra;
        if (std::fscanf(schedule, "%f", &extra) != EOF) return 9;
        std::fclose(schedule);
    }
    FILE* f = std::fopen(argv[2], "wb");""",
    }
    for before, after in changes.items():
        if code.count(before) != 1:
            raise ValueError("Pinned FaustCollision render architecture changed: " + before)
        code = code.replace(before, after)
    path.write_text(code, encoding="utf-8")
    return path


def schedule_file(path, columns, blocks):
    """One matrix of physical slots: each row is applied at the same block boundary."""
    if not 1 <= len(columns) <= 19 or len({slot for slot, _, _, _ in columns}) != len(columns):
        raise ValueError("Invalid physical control slots")
    headers, matrix, names = [], [], set()
    for slot, spec, values, initial in columns:
        lo, hi = np.float32(spec["min"]), np.float32(spec["max"])
        values = np.asarray(values, dtype=np.float32)
        name = spec["id"]
        if (not 0 <= slot < 19 or values.shape != (blocks,) or not blocks
                or values[0] != np.float32(initial) or not np.isfinite(values).all()
                or not np.isfinite([lo, hi]).all() or lo >= hi
                or np.any(values < lo) or np.any(values > hi)
                or not name.isascii() or not name.replace("_", "a").isalnum() or name in names):
            raise ValueError("Invalid physical control schedule")
        names.add(name)
        headers.append(f"{slot} {name} {lo:.9g} {hi:.9g}")
        matrix.append(values)
    with path.open("w", encoding="utf-8") as file:
        file.write(f"{len(columns)}\n" + "\n".join(headers) + "\n")
        np.savetxt(file, np.column_stack(matrix), fmt="%.9g")
    return path


def macro_schedule(spec, blocks):
    """Hold, ramp to minimum, hold, ramp to maximum, hold, ramp to default."""
    if blocks % 6:
        raise ValueError("Macro scenario requires six equal segments")
    k = blocks // 6
    lo, hi, default = (spec[key] for key in ("min", "max", "default"))
    return np.concatenate((np.full(k, default), np.linspace(default, lo, k), np.full(k, lo),
                           np.linspace(lo, hi, k), np.full(k, hi), np.linspace(hi, default, k)))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--include-joint", action="store_true", help="Include simultaneous sweeps in the full Acid campaign")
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
    parser.add_argument("--sample-rate", type=int, default=48000,
                        help="reference and renderer sample rate (the 64-frame control quantum is unchanged)")
    parser.add_argument("--scenario", action="append",
                        choices=("all", "free", "static", "phase-sweep", "macro-sweep", "macro-joint"),
                        help="repeat to select independent scenarios; default all is the original admission campaign")
    args = parser.parse_args()
    rate = args.sample_rate
    if rate <= 0:
        parser.error("--sample-rate must be positive")
    selected = set(args.scenario or ("all",))
    generated = args.generated.resolve()
    upstream = args.faustcollision.resolve()
    sys.path.insert(0, str(upstream))
    from tests import compare

    rows = json.loads(args.report.read_text())
    out = args.output.resolve() if args.output else generated / "fidelity"
    out.mkdir(exist_ok=False)
    # Independent deterministic stereo probe: different tones/noise in each input.
    n = 96000  # 1500 control blocks, 2 seconds at the historical 48 kHz rate
    t = np.arange(n) / rate
    rng = np.random.default_rng(42)
    x = np.column_stack((0.2 * np.sin(2*np.pi*83*t), 0.15 * np.sin(2*np.pi*127*t)))
    x += rng.normal(0, 0.015, x.shape)
    x = x.astype(np.float32)
    wavfile.write(out / "input.wav", rate, x)
    x.T.tofile(out / "input.f32")
    scenarios = []
    if selected & {"all", "static", "free"}:
        scenarios.append(("free", [0, 0, 0], None))
    if selected & {"all", "static"}:
        scenarios.append(("positioned", [140, 0.125, 1], None))
    architecture = upstream / "tests/arch_render.cpp"
    if rate != 48000 or selected & {"all", "phase-sweep", "macro-sweep", "macro-joint"}:
        architecture = schedule_architecture(architecture, out / "arch_render_schedule.cpp", rate)
    if selected & {"all", "phase-sweep"}:
        # SC-VST's phase advances over four beats (bpm / 240 per second).
        phase = ((np.arange(n // 64) * 64 / rate * 140 / 240) % 1).astype(np.float32)
        plan = schedule_file(out / "host-phase.txt", [(17, dict(id="hostPhase", min=0, max=1), phase, phase[0])], n // 64)
        scenarios.append(("phase-sweep", [140, float(phase[0]), 1], plan))
    command = [args.sclang, "-D"]
    if args.sclang_config:
        command += ["-l", args.sclang_config.resolve()]
    command += ["--", Path(__file__).with_name("render_direct_reference.scd").resolve()]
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
            run([args.faust, "-I", generated, faust_precision(row), "-ftz", "2",
                 "-a", architecture, generated / (name + ".dsp"), "-o", cpp],
                env=faust_environment(row.get("faustOpt")))
            run([args.cxx, "-O2", "-std=c++17", "-I", args.faust_include.resolve(), cpp, "-o", exe])
            slots = row["macroSlots"]
            if len(slots) != 16 or len({p["id"] for p in slots}) != 16:
                raise ValueError("Expected sixteen distinct physical macro slots")
            defaults = [f"{np.float32(p['default']):.9g}" for p in slots]
            direct = name.startswith("Direct - ")
            # Direct has no transport bus. Only one static render is meaningful.
            local_scenarios = [case for case in scenarios if not direct or case[0] == "free"]
            if selected & {"all", "macro-sweep"}:
                for slot, spec in enumerate(slots):
                    if spec["id"] not in row["translated"]:
                        continue
                    key = f"macro-{slot:02d}-{spec['id']}"
                    plan = schedule_file(test / (key + ".txt"), [(slot, spec, macro_schedule(spec, n // 64), defaults[slot])], n // 64)
                    local_scenarios.append((key, [0, 0, 0], plan))
            if "macro-joint" in selected or ("all" in selected and (direct or args.include_joint) and len(row["translated"]) > 1):
                # Reverse alternating trajectories so the linked controls do not
                # all hit the same end of their respective ranges at once.
                columns = []
                for slot, spec in enumerate(slots):
                    if spec["id"] in row["translated"]:
                        sweep = macro_schedule(spec, n // 64)
                        if slot % 2:
                            sweep = sweep[::-1]
                        columns.append((slot, spec, sweep, defaults[slot]))
                plan = schedule_file(test / "macro-joint.txt", columns, n // 64)
                local_scenarios.append(("macro-joint", [0, 0, 0], plan))
            if not local_scenarios:
                raise ValueError("No control scenarios")
            for scenario, host, plan in local_scenarios:
                score = test / (scenario + ".osc")
                ref = test / (scenario + "-sc.wav")
                actual = test / (scenario + "-faust.f32")
                if scenario == "phase-sweep" and "hostPhase" not in row["translated"]:
                    raise ValueError("Transport phase missing from the translated physical slots")
                run([*command, generated / (name + ".scsyndef"), score, n, rate,
                     *defaults, *host, *([plan] if plan else [])])
                sc = [args.scsynth, "-N", score, out / "input.wav", ref, rate, "WAV",
                      "float", "-i", 2, "-o", 2, "-z", 64, "-w", 1024, "-m", 131072]
                if args.sc_plugins:
                    sc += ["-U", args.sc_plugins.resolve()]
                rendered = run(sc)
                if any(word in rendered.stdout + rendered.stderr for word in ("FAILURE", "ERROR", "exceeded")):
                    raise RuntimeError(f"scsynth failed: {rendered.stdout[-1000:]}")
                run([exe, out / "input.f32", actual, n, *(["--schedule-file", plan] if plan else []), *(
                    f"{control}={value}" for control, value in zip(
                        ("hostBpm", "hostPhase", "hostPositioned"), host)
                    if control in row["translated"]), *(f"{spec['id']}={value}"
                    for spec, value in zip(slots, defaults) if spec["id"] in row["translated"])])
                sr, a = wavfile.read(ref)
                b = np.fromfile(actual, dtype=np.float32).reshape(2, n).T
                if sr != rate or a.shape[0] < n or a.shape[1:] != (2,) or not np.isfinite(a).all() or not np.isfinite(b).all():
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
