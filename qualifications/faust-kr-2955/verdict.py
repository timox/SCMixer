"""Record exactly the comparisons in the prior proof on the new compiler."""
import json
from pathlib import Path
import math

def data(n, size):
    rows = json.loads(Path(n+".json").read_text())
    assert len(rows) == size, (n, len(rows), size)
    return rows

def exact(rows, keys):
    return all(r[k] == 0 for r in rows for k in keys)

def under(rows, key):
    return all(math.isfinite(r[key]) and r[key] <= r["threshold"] for r in rows)

rest = data("rest-results", 12)
speed = data("speed-results", 24)
speed_base = [r for r in speed if r["mode"] == "prior base"]
speed_mod = [r for r in speed if r["mode"] != "prior base"]
filter_base = data("filter-base-results", 12)
filter_mod = data("filter-mod-results", 12)
filter_sc = data("filter-sc-results", 12)
import hashlib
prior = json.loads(Path("expected-inputs.json").read_text())
identities = {p: hashlib.sha256(Path(p).read_bytes()).hexdigest() == sha for p, sha in prior.items()}
Path("input-identities-results.json").write_text(json.dumps(identities,indent=2))
checks = {
    "eventSchedulesExact": all(v for p,v in identities.items() if p.endswith(".evt")),
    "baseHeldOracleAndPartitions": exact(rest, ("candidateVsAligned","partition")),
    "oscillatorBaseExact": len(speed_base) == 12 and exact(speed_base, ("max",)),
    "oscillatorSC": len(speed_mod) == 12 and under(speed_mod,"kr"),
    "oscillatorModulationOraclePartitionNeutral": exact(speed_mod, ("maxVsFirst","maxVsOracle","partition","neutral")),
    "filterBaseExact": exact(filter_base, ("max",)),
    "filterModulationPartitionNeutral": exact(filter_mod, ("max","partition","neutral")),
    "filterSC": under(filter_sc, "score"),
}
Path("verdict-results.json").write_text(json.dumps(checks,indent=2))
print(checks,flush=True)
if not all(checks.values()):
    raise SystemExit(1)
