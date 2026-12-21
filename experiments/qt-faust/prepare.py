"""Generate two test SynthDefs from the repository contract, never from a session."""
import json
from pathlib import Path

contract = Path(__file__).resolve().parents[2] / "engine/src/contract/sc-dsp.json"
effects = {item["id"]: item for item in json.loads(contract.read_text(encoding="utf-8"))["effects"]}
build = Path("build")
build.mkdir(exist_ok=False)
(build / "meta").mkdir()
(build / "synthdefs").mkdir()
script = []
for name, key in [("deckEq", "scmixer.djeq"), ("deckVcf", "scmixer.djvcf")]:
    effect = effects[key]
    params = {p["name"]: dict(p, warp="lin") for p in effect["parameters"]}
    args = ", ".join(f"{k}={float(v['default'])}" for k, v in params.items())
    script.append(
        f'SynthDef(\\{name}, {{ |{args}| var input = SoundIn.ar([0,1]); '
        f'Out.ar(0, {effect["expression"]}); }}).writeDefFile('
        'thisProcess.nowExecutingPath.dirname +/+ "synthdefs");'
    )
    meta = dict(name=name, scsyndef=str((build / "synthdefs" / f"{name}.scsyndef").resolve()), specs=params)
    (build / "meta" / f"{name}.json").write_text(json.dumps(meta))
(build / "pair.scd").write_text("\n".join(script + ["0.exit;"]), encoding="utf-8")
