"""Import qualified generated SC-VST sources into the existing native Faust snapshot.

SC-VST remains the source owner. Consume the same translator output and proof,
never copy a hand-written DSP or establish another runtime catalogue.
"""
import argparse
import hashlib
import json
from pathlib import Path
import re

from bind_direct import TRANSPORT_SPECS
from faust_ui import sliders, verify_faust_ui


def sha(path, *, canonical_text=False):
    data = path.read_bytes()
    # Git may expand LF to CRLF on Windows. Canonicalize only repository
    # text provenance; qualified generated programs keep exact byte hashes.
    if canonical_text:
        data = data.replace(b"\r\n", b"\n")
    return hashlib.sha256(data).hexdigest()


def snapshot(catalogue, generated, report_path, evidence_path, sc_vst):
    report = json.loads(report_path.read_text(encoding="utf-8"))
    evidence = json.loads(evidence_path.read_text(encoding="utf-8"))
    evidence_hash = sha(evidence_path, canonical_text=True)
    if evidence["compiledReportSha256"] != sha(report_path):
        raise ValueError("Compilation report differs from the qualification evidence")
    rows = {r["source"]: r for r in report if r.get("faustCompiled")}
    verified = {r["source"]: r for r in evidence["results"]}
    if len(verified) != len(evidence["results"]) or set(rows) != set(verified):
        raise ValueError("Incomplete qualification evidence")
    entries = []
    for path, row in rows.items():
        proof = verified[path]
        if proof["comparison"] != row["comparison"] or "error" in proof:
            raise ValueError("Inconsistent comparison: " + path)
        slots = {p["id"]: p for p in row["macroSlots"] if p["id"] in row["translated"]}
        required = {"free", "positioned", "phase-sweep", *(f"macro-{i:02d}-{p['id']}"
                    for i, p in enumerate(row["macroSlots"]) if p["id"] in slots)}
        if required != proof["scenarios"].keys():
            raise ValueError("Incomplete scenarios: " + path)
        qualification = proof.get("compilerQualification")
        scenarios = proof["scenarios"]
        environment = {}
        if qualification is not None:
            if (qualification["sourceHashes"] != proof["sourceHashes"]
                    or qualification["compilerFlags"] != evidence["compilerFlags"]
                    or qualification["inputSha256"] != evidence["inputSha256"]
                    or qualification["scenarios"].keys() != required | {"macro-joint"}):
                raise ValueError("Inconsistent compiler qualification: " + path)
            scenarios = qualification["scenarios"]
            environment = qualification["compilerEnvironment"]
            if not isinstance(environment, dict) or not environment:
                raise ValueError("Missing qualified compiler environment: " + path)
        if not all(s["pass"] and s["score"] is not None and 0 <= s["score"] <= row["comparison"]["tolerance"]
                   for s in scenarios.values()):
            continue
        name = Path(path).stem
        match = re.fullmatch(r"Acid - (\d{2}) .+", name)
        if not match or Path(path).parent.as_posix() != "examples/direct":
            raise ValueError("Unexpected source identity: " + path)
        dsp = generated / (name + ".dsp")
        source_bytes = dsp.read_bytes()
        source_hash = hashlib.sha256(source_bytes).hexdigest()
        if source_hash != proof["sourceHashes"]["faust"] or sha(generated / (name + ".scsyndef")) != proof["sourceHashes"]["synthDef"]:
            raise ValueError("Source differs from qualified program: " + path)
        info = json.loads((generated / (name + ".dsp.json")).read_text(encoding="utf-8"))
        specs = {**slots, **TRANSPORT_SPECS}
        verify_faust_ui(info, 2, 2, specs)
        parameters = []
        for control in sliders(info["ui"]):
            key = control["label"]
            p = specs[key]
            entry = dict(id=key, address=control["address"], min=p["min"], max=p["max"], default=p["default"],
                         step=control["step"], unit="", scale="linear")
            if key in TRANSPORT_SPECS:
                entry["role"] = "transport"
            parameters.append(entry)
        entries.append(dict(id="scvst.acid" + match.group(1), name=name, category="Acid",
                            descriptor=dict(schema=1, sourceSha256=source_hash, inputs=2, outputs=2,
                                            parameters=parameters, libraries=["sc.lib", "sctables.lib"],
                                            compilerOptions=["-ftz", "2"],
                                            **({"compilerEnvironment": environment} if environment else {})),
                            sourcePath=f"https://github.com/timox/SC-VST/blob/{evidence['scVstCommit']}/{path}",
                            source=source_bytes.decode("utf-8"), profiles={},
                            provenance=dict(repository="timox/SC-VST", commit=evidence["scVstCommit"],
                                            path=path, originalSha256=sha(sc_vst / path, canonical_text=True),
                                            faustCollisionCommit=evidence["faustCollisionCommit"],
                                            qualificationSha256=evidence_hash)))
    if not entries:
        raise ValueError("No effects passed all qualification scenarios")
    previous = catalogue["effects"]
    owned = [fx for fx in previous if fx.get("provenance", {}).get("repository") != "timox/SC-VST"]
    if not {fx["id"] for fx in previous if fx not in owned} <= {fx["id"] for fx in entries}:
        raise ValueError("An existing admission lost qualification; explicit review required")
    merged = owned + entries
    for key in ("id", "name"):
        if len({fx[key] for fx in merged}) != len(merged):
            raise ValueError("Catalogue collision: " + key)
    return dict(schema=catalogue["schema"], effects=merged)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("catalogue", "generated", "report", "evidence", "sc-vst"):
        parser.add_argument("--" + name, type=Path, required=True)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    current = args.catalogue.read_text(encoding="utf-8")
    result = snapshot(json.loads(current), args.generated, args.report, args.evidence, args.sc_vst)
    text = json.dumps(result, ensure_ascii=False, indent=2) + "\n"
    if args.check:
        if text != current:
            raise SystemExit("Stale SC-VST snapshot")
    else:
        args.catalogue.write_text(text, encoding="utf-8")


if __name__ == "__main__":
    main()
