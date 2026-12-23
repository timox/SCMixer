"""Generate the portable SynthDefs from the repository contract and SuperCollider code, never from a session."""
import json
from pathlib import Path

root = Path(__file__).resolve().parents[2]
contract = root / "engine/src/contract/sc-dsp.json"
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

# Master and Cue use SCMixer's own equalizer: the SuperCollider functions are taken as they are.
source = (root / "engine/sc/source-defs.scd").read_text(encoding="utf-8")
helpers = [line for line in source.splitlines() if line.startswith(("~mxName = ", "~mxCtl = ", "~mxLg = "))]
mxName = source[source.index("~mxName = "):source.index("~mxCtl = ")]
chain = source[source.index("// dsp:begin mxLR4Bands"):source.index("// dsp:end mxEqChain")]
if len(helpers) != 3 or "~mxEqChain = " not in chain:
    raise SystemExit("source-defs.scd: functions of the equalizer not found")
eq = json.loads((root / "engine/src/contract/portable-eq.json").read_text(encoding="utf-8"))
script += [mxName, helpers[1], helpers[2], chain,
           "SynthDef(\\busEq, { Out.ar(0, ~mxEqChain.(SoundIn.ar([0,1]), nil, %s)) }).writeDefFile("
           "thisProcess.nowExecutingPath.dirname +/+ \"synthdefs\");" % float(eq["lowFreq"])]
specs = {key: dict(min=spec["min"], max=spec["max"], default=spec["default"], warp=spec["warp"])
         for key, spec in eq["controls"].items()}
meta = dict(name="busEq", scsyndef=str((build / "synthdefs" / "busEq.scsyndef").resolve()), specs=specs)
(build / "meta" / "busEq.json").write_text(json.dumps(meta))
(build / "pair.scd").write_text("\n".join(script + ["0.exit;"]), encoding="utf-8")
