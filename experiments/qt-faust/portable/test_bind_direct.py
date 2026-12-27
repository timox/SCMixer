import copy
import unittest

from translator import scsyndef
from bind_direct import bind_direct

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


if __name__ == "__main__":
    unittest.main()
