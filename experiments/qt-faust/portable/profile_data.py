"""Strict numeric profile. Never interpolate dispatch strings into build commands."""
import json
import re
from pathlib import Path

DEFAULT = [0, 0, 0, 0, 0, 1000, .707, 0, 0, 0, 0]
BOUNDS = [(-60, 12), (-30, 6), (-30, 6), (-30, 6), (-30, 6),
          (30, 10000), (.5, 6), (0, 1), (-60, 0), (0, 1), (0, 1)]


def validate(data):
    if type(data) is not dict or set(data) != {"first", "strips"}:
        raise ValueError("Invalid DJ profile")
    first, strips = data["first"], data["strips"]
    if not all(type(a) is list and len(a) == 6 for a in (first, strips)):
        raise ValueError("Expected four decks, Master and Cue")
    if any(type(n) is not int or not 1 <= n <= 255 for n in first):
        raise ValueError("Invalid ASIO channel")
    for group in (first[:4], first[4:]):
        if len({c for n in group for c in (n, n+1)}) != 2 * len(group):
            raise ValueError("Overlapping stereo pairs")
    for index, row in enumerate(strips):
        if type(row) is not list or len(row) != len(DEFAULT):
            raise ValueError("Invalid strip")
        for k, v in enumerate(row):
            lo, hi = BOUNDS[k]
            if index >= 4 and k not in (8, 9):
                lo, hi = (-12, 12) if k in (1, 2, 4) else (DEFAULT[k], DEFAULT[k])
            if type(v) not in (int, float) or not lo <= v <= hi or (k in (7, 9, 10) and v not in (0, 1)):
                raise ValueError(f"Invalid parameter {k} in strip {index+1}")


def generate(payload, folder, model_name=""):
    data = json.loads(payload) if payload else dict(first=[1, 3, 5, 7, 1, 3], strips=[DEFAULT]*6)
    if isinstance(data, dict) and "format" in data:
        if data.pop("format") != "scmixer.mixer4.v1":
            raise ValueError("Format Mixer inconnu")
    validate(data)
    literal = lambda a: json.dumps(a, allow_nan=False).replace("[", "{").replace("]", "}")
    (folder / "Profile.h").write_text(
        "#pragma once\ninline constexpr int firstChannel[6]=" + literal(data["first"]) +
        ";\ninline constexpr double initial[6][11]=" + literal(data["strips"]) + ";\n")
    model = json.loads(Path(__file__).with_name("model.json").read_text(encoding="utf-8"))
    if payload:
        model.pop("presetSha256")
        model["name"] = "SCMixer DJ"
    if model_name:
        if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9 -]*", model_name):
            raise ValueError("Nom du modèle attendu : lettres ASCII, chiffres, espaces et tirets, début alphanumérique")
        model["name"] = model_name
    with (folder / "Profile.h").open("a", encoding="utf-8") as header:
        header.write("inline constexpr char modelName[]=" + json.dumps(model["name"]) + ";\n")
    for i, strip in enumerate(model["inputs"] + model["outputs"]):
        strip["first"] = data["first"][i]
        strip["settings"] = data["strips"][i]
        if i < 4:
            strip["cue"] = bool(strip["settings"][10])
            strip["effects"][1]["bypass"] = not strip["settings"][7]
    (folder / "model.json").write_text(json.dumps(model, indent=2), encoding="utf-8")
