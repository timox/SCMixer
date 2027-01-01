"""Validate the actual empty circuit, through the common native executor."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile

from graph_data import write_graph_data
from portable_defs import write_header, ROOT, HERE


def main(include, compiler="g++"):
    with tempfile.TemporaryDirectory() as directory:
        out = Path(directory)
        # Generate the same model and plan as the authoring API, not a fixture
        # maintained independently of CircuitContent.
        graphs = json.loads(subprocess.check_output(
            ["node", "--input-type=module", "-e", """
import {CircuitSupervisor} from './engine/src/session/circuit-supervisor.js';
import {PresetStore} from './engine/src/session/preset-store.js';
import {newCircuit} from './engine/src/session/circuit-model.js';
import {assignInputs} from './engine/src/session/source-inputs.js';
const store = new PresetStore(process.argv[1]);
const supervisor = new CircuitSupervisor(store, () => {});
const source = assignInputs({id:'src-1',name:'Stéréo'}, [{first:1,width:2}]);
const graphs = [
  newCircuit('standalone', source, [{firstChannel:1,width:2}], {withTransit:true}),
  newCircuit('vst3', undefined, undefined, {withTransit:true})
].map(content => {
  const preset = store.createCircuit(content.deliveryTarget, content, true);
  const review = supervisor.review(supervisor.read(preset.id));
  if (review.problems) throw Error(review.problems.join('\\n'));
  return review.portable;
});
console.log(JSON.stringify(graphs));
""", str(out)], cwd=ROOT, timeout=30))
        for graph in graphs:
            if graph["defs"]:
                raise RuntimeError("Le circuit vide ne doit embarquer aucun DSP")
            write_header([], [], out)
            write_graph_data(graph, [], out)
            exe = out / "shell-test.exe"
            subprocess.run([compiler, "-std=c++17", "-O2", "-I", out, "-I", HERE, "-I", include,
                            HERE / "test_circuit_shell.cpp", "-o", exe], check=True, timeout=120)
            subprocess.run([exe], check=True, timeout=10)


if __name__ == "__main__":
    main(*sys.argv[1:])
