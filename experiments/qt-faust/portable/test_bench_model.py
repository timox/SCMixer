import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from bench_model import prepare_model
from profile_data import DEFAULT_MODEL


class BenchmarkModel(unittest.TestCase):
    def test_selection(self):
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            ordinary = prepare_model({}, out, False)
            self.assertEqual(ordinary, json.loads(DEFAULT_MODEL.read_text(encoding="utf-8"))["graph"])
            graph = prepare_model({}, out, True)
            self.assertEqual(len(graph["defs"]), 9)
            self.assertEqual(graph["defs"][6]["name"], "mx_output_eq")
            for lane in graph["lanes"][:4]:
                vcf = lane["ops"][2]
                self.assertEqual(vcf["def"], 1)
                self.assertFalse(vcf.get("bypass"))
                self.assertEqual(vcf["args"]["enabled"], 1)

    def test_explicit_export(self):
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            data = json.loads(Path(__file__).with_name("bench-model.json").read_text(encoding="utf-8"))
            data["model"] = {"id": "preset-1", "revision": "a" * 64, "layoutRevision": "b" * 64}
            vcf = data["graph"]["lanes"][0]["ops"][2]
            vcf["args"]["mxVar0"] = 900
            self.assertEqual(prepare_model({"model": json.dumps(data)}, out, True), data["graph"])
            lane = data["graph"]["lanes"][0]
            lane["inputs"].reverse()
            with self.assertRaisesRegex(ValueError, "routage"):
                prepare_model({"model": json.dumps(data)}, out, True)
            lane["inputs"].reverse()
            cue = lane["destinations"][1]
            cue["mute"] = False
            with self.assertRaisesRegex(ValueError, "routage"):
                prepare_model({"model": json.dumps(data)}, out, True)
            cue["mute"] = True
            vcf["bypass"] = True
            with self.assertRaisesRegex(ValueError, "DJ VCF"):
                prepare_model({"model": json.dumps(data)}, out, True)


if __name__ == "__main__":
    unittest.main()
