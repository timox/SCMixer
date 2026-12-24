"""Use the four-deck fixture only for the fixed-topology timing harness."""
from pathlib import Path

from profile_data import generate


def prepare_model(inputs, out, benchmark):
    supplied = inputs.get("model", "")
    profile = supplied
    if benchmark and not supplied:
        profile = Path(__file__).with_name("bench-model.json").read_text(encoding="utf-8")
    graph = generate(profile, out, inputs.get("model_name", ""), require_export=bool(supplied))
    if benchmark:
        # The NRT control IDs and the compiled kernels both depend on this order.
        rows = [[op for op in lane["ops"] if "def" in op] for lane in graph["lanes"]]
        active = [[op["def"] for op in row if not op.get("bypass")] for row in rows]
        if (len(graph["defs"]) != 9 or active != [[0, 1, 2, 3]] * 4 + [[4, 5, 6, 7, 8]] * 2
                or graph["defs"][6]["name"] != "mx_output_eq"
                or any(row[1].get("sheet", {}).get("stage") != "scmixer.djvcf"
                       or row[1]["args"].get("enabled") != 1 for row in rows[:4])):
            raise ValueError("Le banc exige quatre DJ VCF actifs et deux sorties avec EQ en d6")
    return graph
