import math
import struct
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import transition_compare


class TransitionCompareTest(unittest.TestCase):
    def run_compare(self, perturbation=0.0, shift=0):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            reference = root / "reference.raw"
            candidate = root / "candidate.raw"
            plan = root / "plan.tsv"
            plan.write_text("65536\t0\tbassDb\t6\n", encoding="utf-8")
            with reference.open("wb") as a, candidate.open("wb") as b:
                for frame in range(transition_compare.FRAMES):
                    for channel in range(transition_compare.CHANNELS):
                        reference_value = 0.1 * math.sin(2 * math.pi * (channel + 2) * frame / 1024)
                        candidate_value = 0.1 * math.sin(2 * math.pi * (channel + 2) * (frame - shift) / 1024)
                        a.write(struct.pack("<f", reference_value))
                        b.write(struct.pack("<f", candidate_value
                                            + (perturbation if frame == 65536 and channel == 0 else 0)))
            return subprocess.run(
                [sys.executable, str(Path(transition_compare.__file__)), str(reference), str(candidate), str(plan)],
                check=False, capture_output=True, text=True,
            )

    def test_identical_render_passes(self):
        result = self.run_compare()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_discontinuity_fails(self):
        result = self.run_compare(1e-3)
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn("continuity", result.stdout)

    def test_one_sample_phase_shift_fails(self):
        result = self.run_compare(shift=1)
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertRegex(result.stdout, r"check phase_deg .* FAIL")


if __name__ == "__main__":
    unittest.main()
