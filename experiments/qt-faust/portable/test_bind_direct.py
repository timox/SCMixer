import copy
import hashlib
import json
from pathlib import Path
import tempfile
import unittest

from translator import scsyndef
from bind_direct import TRANSPORT_SPECS, bind_direct
from sync_sc_vst import snapshot

C, R, U = scsyndef.Const, scsyndef.Ref, scsyndef.UGen


class DirectBindingTest(unittest.TestCase):
    def setUp(self):
        self.specs = {f"macro{i}": {"min": 0, "max": 1, "default": 0.5} for i in range(16)}
        self.graph = scsyndef.SynthDef("timoxDirect", [], [], {}, [
            U(0, "In", "ar", 0, [C(2)], ["ar", "ar"]),
            U(1, "In", "kr", 0, [C(0)], ["kr"] * 16),
            U(2, "In", "kr", 0, [C(16)], ["kr"] * 3),
            U(3, "BinaryOpUGen", "ar", 2, [R(0, 0), R(1, 0)], ["ar"]),
            U(4, "Out", "ar", 0, [C(0), R(3, 0), R(0, 1)], []),
        ])

    def test_only_bus_contract_changes(self):
        before = copy.deepcopy(self.graph)
        bound, meta = bind_direct(self.graph, scsyndef, self.specs)
        self.assertEqual(self.graph, before)
        self.assertEqual(bound.ugens[0].cls, "NumOutputBuses")
        self.assertEqual(bound.ugens[1].inputs, [R(0, 0)])
        self.assertEqual(bound.ugens[2].cls, "Control")
        self.assertEqual(bound.ugens[3].special, 16)
        self.assertEqual(bound.ugens[4], U(4, "BinaryOpUGen", "ar", 2, [R(1, 0), R(2, 0)], ["ar"]))
        self.assertEqual(bound.ugens[5], U(5, "Out", "ar", 0, [C(0), R(4, 0), R(1, 1)], []))
        self.assertEqual(len(meta["specs"]), 19)
        self.assertEqual(list(bound.param_names.values())[-3:], ["hostBpm", "hostPhase", "hostPositioned"])

    def test_wrong_bus_or_width_is_rejected(self):
        for value in (C(7), R(0, 0)):
            graph = copy.deepcopy(self.graph)
            graph.ugens[2].inputs = [value]
            with self.assertRaises(ValueError):
                bind_direct(graph, scsyndef, self.specs)
        graph = copy.deepcopy(self.graph)
        graph.ugens[1].output_rates.pop()
        with self.assertRaises(ValueError):
            bind_direct(graph, scsyndef, self.specs)

    def test_no_hidden_or_duplicate_controls(self):
        graph = copy.deepcopy(self.graph)
        graph.params = [0]
        with self.assertRaises(ValueError):
            bind_direct(graph, scsyndef, self.specs)
        graph = copy.deepcopy(self.graph)
        graph.ugens[2].inputs = [C(0)]
        graph.ugens[2].output_rates = ["kr"] * 16
        with self.assertRaises(ValueError):
            bind_direct(graph, scsyndef, self.specs)


class SnapshotSourceTest(unittest.TestCase):
    def test_qualified_crlf_source_is_preserved(self):
        # This fixture tests only byte identity during import, not DSP fidelity.
        def digest(data):
            return hashlib.sha256(data).hexdigest()

        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            name = "Acid - 01 Fixture"
            relative = "examples/direct/" + name + ".scd"
            original = root / relative
            original.parent.mkdir(parents=True)
            original.write_bytes(b"fixture\r\n")
            program = b"process = _, _;\r\n"
            synth = b"fixture synthdef"
            (root / (name + ".dsp")).write_bytes(program)
            (root / (name + ".scsyndef")).write_bytes(synth)
            (root / (name + ".dsp.json")).write_text(json.dumps({
                "inputs": 2, "outputs": 2,
                "ui": [{"type": "hslider", "label": key, "address": "/" + key,
                        "min": spec["min"], "max": spec["max"], "init": spec["default"], "step": 0.01}
                       for key, spec in TRANSPORT_SPECS.items()],
            }), encoding="utf-8")
            comparison = {"tolerance": 0.01}
            report = root / "report.json"
            report.write_bytes(json.dumps([{"source": relative, "faustCompiled": True, "comparison": comparison,
                                           "macroSlots": [], "translated": []}]).encode("utf-8"))
            evidence = root / "evidence.json"
            evidence.write_bytes(json.dumps({
                "compiledReportSha256": digest(report.read_bytes()),
                "scVstCommit": "fixture",
                "faustCollisionCommit": "fixture",
                "compilerFlags": ["-ftz", "2"],
                "inputSha256": "fixture",
                "results": [{"source": relative, "comparison": comparison,
                             "scenarios": {case: {"pass": True, "score": 0}
                                           for case in ("free", "positioned", "phase-sweep")},
                             "sourceHashes": {"faust": digest(program), "synthDef": digest(synth)}}],
            }).encode("utf-8"))
            entry = snapshot({"schema": 1, "effects": []}, root, report, evidence, root)["effects"][0]
            self.assertEqual(entry["source"].encode("utf-8"), program)
            self.assertEqual(entry["descriptor"]["sourceSha256"], digest(entry["source"].encode("utf-8")))
            self.assertEqual(entry["provenance"]["originalSha256"], digest(b"fixture\n"))
            self.assertNotIn("compilerEnvironment", entry["descriptor"])
            qualified = json.loads(evidence.read_bytes())
            proof = qualified["results"][0]
            proof["compilerQualification"] = {
                "sourceHashes": proof["sourceHashes"],
                "compilerFlags": qualified["compilerFlags"],
                "inputSha256": qualified["inputSha256"],
                "compilerEnvironment": {"FAUST_OPT": "FAUST_SIG_NO_NORM"},
                "scenarios": {**proof["scenarios"], "macro-joint": {"pass": True, "score": 0}},
            }
            evidence.write_bytes(json.dumps(qualified).encode("utf-8"))
            entry = snapshot({"schema": 1, "effects": []}, root, report, evidence, root)["effects"][0]
            self.assertEqual(entry["descriptor"]["compilerEnvironment"], {"FAUST_OPT": "FAUST_SIG_NO_NORM"})
            del proof["compilerQualification"]["scenarios"]["macro-joint"]
            evidence.write_bytes(json.dumps(qualified).encode("utf-8"))
            with self.assertRaisesRegex(ValueError, "Inconsistent compiler qualification"):
                snapshot({"schema": 1, "effects": []}, root, report, evidence, root)



if __name__ == "__main__":
    unittest.main()
