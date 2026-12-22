"""Validate exported mixer profiles before generating build data."""
from copy import deepcopy
import base64
import binascii
import hashlib
import json
import re
import struct
from pathlib import Path

DEFAULT = [0, 0, 0, 0, 0, 1000, .707, 0, 0, 0, 0]
BOUNDS = [(-60, 12), (-30, 6), (-30, 6), (-30, 6), (-30, 6),
          (30, 10000), (.5, 6), (0, 1), (-60, 0), (0, 1), (0, 1)]


LABELS = {"gain", "air", "presence", "body", "bass", "frequency", "resonance",
          "filter", "level", "mute", "cue", "high", "mid", "low"}


def validate_layout(layout, inputs):
    if type(layout) is not dict or set(layout) - {"verticalEq", "labels", "columnLabels", "columnOrder"}:
        raise ValueError("Présentation Mixer invalide")
    if type(layout.get("verticalEq", False)) is not bool:
        raise ValueError("Orientation EQ invalide")
    order = layout.get("columnOrder", list(range(inputs)))
    if type(order) is not list or any(type(index) is not int for index in order) or sorted(order) != list(range(inputs)):
        raise ValueError("Invalid column order")
    columns = layout.get("columnLabels", {})
    if type(columns) is not dict or any(not re.fullmatch(r"0|[1-9][0-9]{0,2}", key) or int(key) >= inputs or type(label) is not str
            or not 1 <= len(label) <= 32 or not label.isprintable() for key, label in columns.items()):
        raise ValueError("Invalid column labels")
    labels = layout.get("labels", {})
    if type(labels) is not dict or set(labels) - LABELS:
        raise ValueError("Commande inconnue dans les libellés Mixer")
    for label in labels.values():
        if (type(label) is not str or label != label.strip() or not 1 <= len(label) <= 12
                or not label.isprintable() or any(ord(char) > 0xffff for char in label)):
            raise ValueError("Chaque libellé Mixer doit contenir 1 à 12 caractères imprimables")


ICON_LIMIT = 40 * 1024


def decode_icon(value):
    if type(value) is not str or len(value) > 4 * ((ICON_LIMIT + 2) // 3):
        raise ValueError("L’icône doit être un fichier .ico de 40 Kio maximum")
    try:
        icon = base64.b64decode(value, validate=True)
    except (ValueError, binascii.Error) as error:
        raise ValueError("Encodage de l’icône invalide") from error
    if not 6 <= len(icon) <= ICON_LIMIT:
        raise ValueError("Taille de l’icône invalide")
    reserved, kind, count = struct.unpack_from("<HHH", icon)
    table_end = 6 + 16 * count
    if reserved or kind != 1 or not count or table_end > len(icon):
        raise ValueError("En-tête ICO invalide")
    for entry in range(count):
        size, offset = struct.unpack_from("<II", icon, 6 + 16 * entry + 8)
        if not size or offset < table_end or offset + size > len(icon):
            raise ValueError("Image ICO tronquée")
    return icon


def validate(data):
    if type(data) is not dict or not {"first", "strips"} <= set(data) or set(data) - {"first", "strips", "stripScales", "program"}:
        raise ValueError("Invalid DJ profile")
    first, strips = data["first"], data["strips"]
    if type(first) is not list or type(strips) is not list or not 3 <= len(first) <= 130 or len(strips) != len(first):
        raise ValueError("Expected stereo strips, Master and Cue")
    inputs = len(first) - 2
    scales = data.get("stripScales", [1] * inputs)
    if type(scales) is not list or len(scales) != inputs or any(type(v) not in (int, float) or not 0 <= v <= 4 for v in scales):
        raise ValueError("Invalid strip scales")
    if any(type(n) is not int or not 1 <= n <= 255 for n in first):
        raise ValueError("Invalid ASIO channel")
    if "program" in data:
        program = data["program"]
        if type(program) is not list or len(program) != inputs:
            raise ValueError("Invalid program")
        for chain in program:
            if type(chain) is not list:
                raise ValueError("Invalid strip program")
            live = set()
            for step in chain:
                if type(step) is not list or len(step) < 3 or any(type(v) is not int or v not in (0, 1) for v in step[:3]):
                    raise ValueError("Invalid effect")
                kind, controlled, _, *params = step
                bounds = BOUNDS[1:5] if kind == 0 else BOUNDS[5:7]
                if len(params) != len(bounds) or any(type(v) not in (int, float) or not lo <= v <= hi
                                                    for v, (lo, hi) in zip(params, bounds)):
                    raise ValueError("Invalid effect settings")
                if controlled:
                    if kind in live:
                        raise ValueError("Duplicate live controls")
                    live.add(kind)
    for group in (first[:inputs], first[inputs:]):
        if len({c for n in group for c in (n, n+1)}) != 2 * len(group):
            raise ValueError("Overlapping stereo pairs")
    for index, row in enumerate(strips):
        if type(row) is not list or len(row) != len(DEFAULT):
            raise ValueError("Invalid strip")
        for k, v in enumerate(row):
            lo, hi = BOUNDS[k]
            if index >= inputs and k not in (8, 9):
                lo, hi = (-12, 12) if k in (1, 2, 4) else (DEFAULT[k], DEFAULT[k])
            if type(v) not in (int, float) or not lo <= v <= hi or (k in (7, 9, 10) and v not in (0, 1)):
                raise ValueError(f"Invalid parameter {k} in strip {index+1}")


def generate(payload, folder, model_name=""):
    data = json.loads(payload) if payload else dict(first=[1, 3, 5, 7, 1, 3], strips=[DEFAULT]*6)
    if isinstance(data, dict) and "format" in data:
        if data.pop("format") not in {"scmixer.mixer4.v1", "scmixer.mixer.v2"}:
            raise ValueError("Format Mixer inconnu")
    if type(data) is not dict:
        raise ValueError("Profil Mixer invalide")
    display_name = data.pop("modelName", "")
    if type(display_name) is not str or (display_name and not display_name.isprintable()):
        raise ValueError("Nom affiché du modèle invalide")
    layout = data.pop("layout", {})
    source_version = data.pop("scmixerVersion", "")
    if type(source_version) is not str or (source_version and
            not re.fullmatch(r"[0-9]{1,5}(?:\.[0-9]{1,5}){2,3}", source_version)):
        raise ValueError("Version de SCMixer invalide")
    icon = decode_icon(data.pop("icon")) if "icon" in data else None
    validate(data)
    inputs = len(data["first"]) - 2
    validate_layout(layout, inputs)
    # User labels stay UTF-8 data, even when they contain C++ punctuation or escape sequences.
    layout_hex = json.dumps(layout, ensure_ascii=False).encode("utf-8").hex()
    program = data.get("program")
    effects, offsets = [], [0]
    for chain in program if program is not None else [[]] * inputs:
        effects.extend([step[:3] + [step[3:] + [0] * (7 - len(step))] for step in chain])
        offsets.append(len(effects))
    literal = lambda a: json.dumps(a, allow_nan=False).replace("[", "{").replace("]", "}")
    (folder / "Profile.h").write_text(
        "#pragma once\ninline constexpr int inputStrips=" + str(inputs) + ";\n" +
        "inline constexpr int firstChannel[]=" + literal(data["first"]) +
        ";\ninline constexpr double initial[][11]=" + literal(data["strips"]) + ";\n" +
        "inline constexpr double stripScales[]=" + literal(data.get("stripScales", [1] * inputs)) + ";\n" +
        "struct EffectStep { int kind, live, enabled; double params[4]; };\n" +
        "inline constexpr bool hasProgram=" + str(program is not None).lower() + ";\n" +
        "inline constexpr EffectStep effectProgram[]=" + literal(effects or [[0, 0, 0, [0, 0, 0, 0]]]) + ";\n" +
        "inline constexpr int effectOffsets[]=" + literal(offsets) + ";\n" +
        'inline constexpr char programJsonHex[]="' + json.dumps(program or []).encode("ascii").hex() + '";\n' +
        'inline constexpr char layoutJsonHex[]="' + layout_hex + '";\n')
    model = json.loads(Path(__file__).with_name("model.json").read_text(encoding="utf-8"))
    if layout:
        model["layout"] = layout
    if source_version:
        model["scmixerVersion"] = source_version
    if icon:
        (folder / "portable.ico").write_bytes(icon)
        model["iconSha256"] = hashlib.sha256(icon).hexdigest()
    if payload:
        model.pop("presetSha256")
        model["name"] = "SCMixer DJ"
    if model_name:
        if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9 -]*", model_name):
            raise ValueError("Nom du modèle attendu : lettres ASCII, chiffres, espaces et tirets, début alphanumérique")
        model["name"] = model_name
    if display_name:
        model["displayName"] = display_name
    display_hex = (display_name or model["name"]).encode("utf-8").hex()
    with (folder / "Profile.h").open("a", encoding="utf-8") as header:
        header.write("inline constexpr char modelName[]=" + json.dumps(model["name"]) + ";\n")
        header.write('inline constexpr char displayNameHex[]="' + display_hex + '";\n')
        header.write("inline constexpr char sourceScmixerVersion[]=" + json.dumps(source_version) + ";\n")
    deck = model["inputs"][0]
    model["inputs"] = [
        {**deepcopy(deck), "name": f"Platine {i+1}"} if i >= len(model["inputs"]) else model["inputs"][i]
        for i in range(inputs)
    ]
    if "stripScales" in data:
        model["stripScales"] = data["stripScales"]
    if program is not None:
        model["program"] = program
    for i, strip in enumerate(model["inputs"] + model["outputs"]):
        strip["first"] = data["first"][i]
        strip["settings"] = data["strips"][i]
        if i < inputs:
            strip["cue"] = bool(strip["settings"][10])
            strip["effects"][1]["bypass"] = not strip["settings"][7]
    (folder / "model.json").write_text(json.dumps(model, indent=2), encoding="utf-8")
