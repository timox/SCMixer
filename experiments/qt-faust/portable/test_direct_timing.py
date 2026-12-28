"""One real NRT invariant: the physical control calendar reaches the intended block."""
import argparse
from pathlib import Path
import tempfile

import numpy as np
from scipy.io import wavfile

from compare_sc_vst import macro_schedule, run, schedule_file


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sclang", default="sclang")
    parser.add_argument("--sclang-config", type=Path)
    parser.add_argument("--scsynth", default="scsynth")
    parser.add_argument("--sc-plugins", type=Path)
    parser.add_argument("--sample-rate", type=int, default=48000)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        probe = root / "probe.scd"
        # Standard SuperCollider control-bus observation. No effect port or replacement.
        probe.write_text(r"""(
SynthDef(\timoxDirect, { Out.ar(0, K2A.ar(In.kr(7)) ! 2) }).writeDefFile(thisProcess.argv[0]);
0.exit;
)
""", encoding="utf-8")
        blocks, size, rate = 1500, 64, args.sample_rate
        spec = dict(id="niveau", min=0, max=0.8, default=0.42)
        values = macro_schedule(spec, blocks)[::-1].astype(np.float32)
        plan = schedule_file(root / "calendar.txt", [(7, spec, values, values[0])], blocks)
        sclang = [args.sclang, "-D"]
        if args.sclang_config:
            sclang += ["-l", args.sclang_config.resolve()]
        run([*sclang, probe, root])
        defaults = [0] * 19
        defaults[7] = f"{values[0]:.9g}"
        osc = root / "score.osc"
        run([*sclang, Path(__file__).with_name("render_direct_reference.scd").resolve(),
             root / "timoxDirect.scsyndef", osc, blocks * size, rate, *defaults, plan])
        input_wave, reference = root / "input.wav", root / "reference.wav"
        wavfile.write(input_wave, rate, np.zeros((blocks * size, 2), dtype=np.float32))
        sc = [args.scsynth, "-N", osc, input_wave, reference, rate, "WAV",
              "float", "-i", 2, "-o", 2, "-z", size]
        if args.sc_plugins:
            sc += ["-U", args.sc_plugins.resolve()]
        result = run(sc)
        assert not any(word in result.stdout + result.stderr for word in ("FAILURE", "ERROR", "exceeded"))
        sr, audio = wavfile.read(reference)
        assert sr == rate and audio.shape[0] >= blocks * size and audio.shape[1:] == (2,)
        assert np.isfinite(audio).all()
        observed = audio[:blocks * size, 0].reshape(blocks, size)
        # K2A ramps from the preceding control sample to the current one across a block.
        v = values.astype(np.float64)
        prev = np.r_[v[0], v[:-1]]
        expected = prev[:, None] + (v - prev)[:, None] * np.arange(size) / size
        error = np.max(np.abs(observed - expected), axis=1)
        # Float32 K2A interpolation can accumulate sub-micro errors.
        bad = int(np.count_nonzero(error > 2e-6))
        print(f"NRT calendar: {blocks} blocks, {bad} misplaced, max error {error.max():.9g}")
        assert bad == 0


if __name__ == "__main__":
    main()
