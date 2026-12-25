"""Resolve one portable model and enforce the fixed topology of timing runs."""
import json
from pathlib import Path

from catalog import catalog
from profile_data import generate


def prepare_model(inputs, out, benchmark):
    supplied = inputs.get("model", "")
    name = inputs.get("model_name", "")
    selected = inputs.get("library")
    if selected is not None:
        if supplied or benchmark:
            raise ValueError("Sélection incompatible avec un export ou un banc de mesure")
        # Only accept a known file stem, never a path from workflow_dispatch.
        files = catalog()
        if selected not in files:
            raise ValueError("Modèle absent de la bibliothèque")
        return generate(files[selected].read_text(encoding="utf-8"), out, selected, require_export=True)
    if not benchmark:
        return generate(supplied, out, name, require_export=bool(supplied))

    fixture = Path(__file__).with_name("bench-model.json").read_text(encoding="utf-8")
    graph = generate(supplied or fixture, out, name, require_export=bool(supplied))
    expected = json.loads(fixture)["graph"]
    # NRT node IDs, stereo input pairs, bus sends and compiled stage indices are fixed.
    # Accept only changes to the DJ EQ and VCF knobs. Never rewrite the user's graph.
    for lane, reference in zip(graph["lanes"][:4], expected["lanes"]):
        for op, ref in zip(lane["ops"][1:3], reference["ops"][1:3]):
            for key in ref["args"]:
                if key.startswith("mxVar") and key in op.get("args", {}):
                    ref["args"][key] = op["args"][key]
    if graph != expected:
        raise ValueError("Le banc exige le routage de bench-model.json et quatre DJ VCF actifs. "
                         "Seuls les paramètres mxVar des DJ EQ et DJ VCF peuvent varier.")
    return graph
