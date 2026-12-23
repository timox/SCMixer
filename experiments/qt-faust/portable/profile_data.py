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


VCF_EXTRA = [(0, 1)] * 3 + [(.05, 10), (0, 4)]
BAND_BOUNDS = [(0, 1), (-80, 0), (.05, 10), (.05, 10), (1, 100), (10, 1000), (0, 16), (-1, 1), (0, 2)]
MULTIBAND_BOUNDS = [(20, 20000)] * 2 + [(0, 4), (-1, 1)] * 8 + BAND_BOUNDS * 3


def within(values, bounds):
    return len(values) == len(bounds) and all(type(v) in (int, float) and lo <= v <= hi
                                             for v, (lo, hi) in zip(values, bounds))


LABELS = {"gain", "air", "presence", "body", "bass", "frequency", "resonance",
          "filter", "level", "mute", "cue", "high", "mid", "low"}


BANDS = ("low", "mid", "high")
DSP_PARAMS = {
    "input": ["gain"],
    "eq": ["enabled", "air", "presence", "body", "bass"],
    "vcf": ["enabled", "frequency", "resonance"],
    "multiband": ["enabled"] + [f"{band}.{key}" for band in BANDS
                                for key in ("bypass", "thresholdDb", "slopeBelow", "slopeAbove", "attackMs", "releaseMs")],
    "mix": ["level", "mute", "cue"],
    "output": ["eq", "level", "mute"],
}
MOVABLE = {"input", "eq", "vcf", "multiband"}
KNOBS = {"classic", "drag", "stepper", "arc"}
FADERS = {"classic", "wide", "bars"}


def printable(value, limit):
    return (type(value) is str and value == value.strip() and 1 <= len(value) <= limit and value.isprintable()
            and all(ord(char) <= 0xffff for char in value))


def present_dsp(program):
    kinds = {"input", "mix", "output"}
    for chain in program if program is not None else [[[0], [1]]]:
        kinds.update(("eq", "vcf", "multiband")[step[0]] for step in chain)
    return kinds


def validate_interface(bricks, program):
    """Mirror of the engine schema: the workflow may receive a JSON edited by hand."""
    if type(bricks) is not dict or set(bricks) - {"knob", "fader", "probe", "tabs", "dsp", "constants"}:
        raise ValueError("Interface du portable invalide")
    if bricks.get("knob", "classic") not in KNOBS or bricks.get("fader", "classic") not in FADERS:
        raise ValueError("Variante de brique inconnue")
    if bricks.get("probe", "spectrogram") not in ("spectrogram", "spectrum"):
        raise ValueError("Variante de sonde inconnue")
    tabs = bricks.get("tabs", [])
    if (type(tabs) is not list or len(tabs) > 6 or len(set(map(str, tabs))) != len(tabs)
            or any(not printable(tab, 24) for tab in tabs)):
        raise ValueError("Onglets du portable invalides")
    kinds = present_dsp(program)
    dsp = bricks.get("dsp", {})
    if type(dsp) is not dict:
        raise ValueError("Briques des traitements invalides")
    for kind, style in dsp.items():
        if kind not in kinds:
            raise ValueError(f"Traitement absent du modèle : {kind}")
        if type(style) is not dict or set(style) - {"tab", "knob", "fader"}:
            raise ValueError(f"Briques du traitement {kind} invalides")
        tab = style.get("tab", 0)
        if (type(tab) is not int or not 0 <= tab <= len(tabs) or (tab and kind not in MOVABLE)
                or style.get("knob", "classic") not in KNOBS or style.get("fader", "classic") not in FADERS):
            raise ValueError(f"Briques du traitement {kind} invalides")
    constants = bricks.get("constants", [])
    known = {f"{kind}.{key}" for kind in kinds for key in DSP_PARAMS[kind]}
    if (type(constants) is not list or any(type(key) is not str or key not in known for key in constants)
            or len(set(constants)) != len(constants)):
        raise ValueError("Constantes du portable invalides")


def validate_layout(layout, inputs, program):
    if type(layout) is not dict or set(layout) - {"interface", "labels", "columnLabels", "columnOrder"}:
        raise ValueError("Présentation Mixer invalide")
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
    if any(not printable(label, 12) for label in labels.values()):
        raise ValueError("Chaque libellé Mixer doit contenir 1 à 12 caractères imprimables")
    validate_interface(layout.get("interface", {}), program)


EQ_CONTRACT = Path(__file__).resolve().parents[3] / "engine/src/contract/portable-eq.json"


def eq_contract():
    path = EQ_CONTRACT if EQ_CONTRACT.is_file() else Path(__file__).with_name("portable-eq.json")
    return json.loads(path.read_text(encoding="utf-8"))


def validate_output_eq(settings):
    """Master and Cue run SCMixer's equalizer: every value stays inside the contract published by the API."""
    contract = eq_contract()
    if type(settings) is not list or len(settings) != 2:
        raise ValueError("Égaliseurs de Master et Cue attendus")
    for eq in settings:
        if type(eq) is not dict or set(eq) - set(contract["controls"]) - set(contract["names"]):
            raise ValueError("Réglage inconnu dans l’égaliseur de sortie")
        for key, value in eq.items():
            spec = contract["controls"].get(key)
            if spec is None:
                if type(value) is not str or len(value) > 40 or (value and not printable(value, 40)):
                    raise ValueError(f"Nom de point invalide : {key}")
            elif spec.get("boolean"):
                if type(value) is not bool:
                    raise ValueError(f"Booléen attendu dans l’égaliseur de sortie : {key}")
            elif type(value) not in (int, float) or not spec["min"] <= value <= spec["max"]:
                raise ValueError(f"Réglage hors plage dans l’égaliseur de sortie : {key}")
        if eq.get("lowMidFreq", 250) >= eq.get("midHighFreq", 4000):
            raise ValueError("lowMidFreq doit être inférieur à midHighFreq")


def validate_constants(constants):
    if type(constants) is not list or len(constants) > 1024:
        raise ValueError("Constantes du circuit invalides")
    for entry in constants:
        if (type(entry) is not dict or set(entry) != {"strip", "stage", "settings"}
                or not printable(entry["strip"], 64) or not printable(entry["stage"], 120)
                or type(entry["settings"]) is not dict or len(entry["settings"]) > 64):
            raise ValueError("Constantes du circuit invalides")
        for key, value in entry["settings"].items():
            if (not printable(key, 40) or type(value) not in (int, float, bool, str)
                    or (type(value) is str and (len(value) > 160 or not value.isprintable()))
                    or (type(value) is float and value != value)):
                raise ValueError("Constante du circuit invalide : " + str(key)[:40])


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
    if type(data) is not dict or not {"first", "strips"} <= set(data) or set(data) - {"first", "strips", "stripScales", "stripOptions", "program"}:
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
    options = data.get("stripOptions", [[0, 0, 0, 1, 0]] * len(first))
    if type(options) is not list or len(options) != len(first) or any(
            type(row) is not list or not within(row, [(0, 1), (0, 2), (0, 2), (0, 4), (-1, 1)]) or row[0] not in (0, 1)
            or (i >= inputs and (row[:2] != [0, 0] or row[3:] != [1, 0])) for i, row in enumerate(options)):
        raise ValueError("Invalid strip options")
    if "program" in data:
        program = data["program"]
        if type(program) is not list or len(program) != inputs:
            raise ValueError("Invalid program")
        for chain in program:
            if type(chain) is not list:
                raise ValueError("Invalid strip program")
            live = set()
            for step in chain:
                if (type(step) is not list or len(step) < 3 or type(step[0]) is not int or step[0] not in (0, 1, 2)
                        or any(type(v) is not int or v not in (0, 1) for v in step[1:3])):
                    raise ValueError("Invalid effect")
                kind, controlled, _, *params = step
                if kind == 2:
                    if (controlled or not within(params, MULTIBAND_BOUNDS) or params[0] >= params[1]
                            or any(params[i] not in (0, 1) for i in (18, 27, 36))):
                        raise ValueError("Invalid multiband settings")
                elif not within(params, BOUNDS[1:5] if kind == 0 else
                                BOUNDS[5:7] + (VCF_EXTRA if len(params) != 2 else [])):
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


def generate(payload, folder, model_name="", require_export=False):
    data = json.loads(payload) if payload else dict(first=[1, 3, 5, 7, 1, 3], strips=[DEFAULT]*6)
    if type(data) is not dict:
        raise ValueError("Profil Mixer invalide")
    profile_format = data.pop("format", None)
    if require_export and profile_format != "scmixer.mixer.v2":
        raise ValueError("Le workflow attend un JSON exporté depuis le modèle SCMixer")
    if profile_format is not None and profile_format not in {"scmixer.mixer4.v1", "scmixer.mixer.v2"}:
        raise ValueError("Format Mixer inconnu")
    display_name = data.pop("modelName", "")
    if type(display_name) is not str or (display_name and not display_name.isprintable()):
        raise ValueError("Nom affiché du modèle invalide")
    reference = data.pop("model", None)
    if require_export and reference is None:
        raise ValueError("Réexportez le modèle depuis SCMixer pour inclure ses révisions validées")
    if reference is not None and (type(reference) is not dict or set(reference) != {"id", "revision", "layoutRevision"}
            or any(type(value) is not str for value in reference.values())
            or not re.fullmatch(r"preset-[1-9][0-9]*", reference["id"])
            or any(not re.fullmatch(r"[a-f0-9]{64}", reference[key]) for key in ("revision", "layoutRevision"))):
        raise ValueError("Référence du modèle SCMixer invalide")
    layout = data.pop("layout", {})
    source_version = data.pop("scmixerVersion", "")
    if type(source_version) is not str or (source_version and
            not re.fullmatch(r"[0-9]{1,5}(?:\.[0-9]{1,5}){2,3}", source_version)):
        raise ValueError("Version de SCMixer invalide")
    icon = decode_icon(data.pop("icon")) if "icon" in data else None
    constants = data.pop("constants", [])
    validate_constants(constants)
    output_eq = data.pop("outputEq", None)
    if output_eq is not None:
        validate_output_eq(output_eq)
    validate(data)
    inputs = len(data["first"]) - 2
    program = data.get("program")
    validate_layout(layout, inputs, program)
    # User labels stay UTF-8 data, even when they contain C++ punctuation or escape sequences.
    layout_hex = json.dumps(layout, ensure_ascii=False).encode("utf-8").hex()
    constants_hex = json.dumps(constants, ensure_ascii=False).encode("utf-8").hex()
    effects, offsets = [], [0]
    for chain in program if program is not None else [[]] * inputs:
        for step in chain:
            params = step[3:]
            if step[0] == 1 and len(params) == 2:
                params += [1, 0, 0, 1, 0]
            effects.append(step[:3] + [params])
        offsets.append(len(effects))
    literal = lambda a: json.dumps(a, allow_nan=False).replace("[", "{").replace("]", "}")
    (folder / "Profile.h").write_text(
        "#pragma once\ninline constexpr int inputStrips=" + str(inputs) + ";\n" +
        "inline constexpr int firstChannel[]=" + literal(data["first"]) +
        ";\ninline constexpr double initial[][11]=" + literal(data["strips"]) + ";\n" +
        "inline constexpr double stripScales[]=" + literal(data.get("stripScales", [1] * inputs)) + ";\n" +
        "inline constexpr double stripOptions[][5]=" + literal(data.get("stripOptions", [[0, 0, 0, 1, 0]] * len(data["first"]))) + ";\n" +
        "struct EffectStep { int kind, live, enabled; double params[45]; };\n" +
        "inline constexpr bool hasProgram=" + str(program is not None).lower() + ";\n" +
        "inline constexpr EffectStep effectProgram[]=" + literal(effects or [[0, 0, 0, [0, 0, 0, 0]]]) + ";\n" +
        "inline constexpr int effectOffsets[]=" + literal(offsets) + ";\n" +
        'inline constexpr char programJsonHex[]="' + json.dumps(program or []).encode("ascii").hex() + '";\n' +
        'inline constexpr char layoutJsonHex[]="' + layout_hex + '";\n' +
        'inline constexpr char constantsJsonHex[]="' + constants_hex + '";\n' +
        "inline constexpr bool hasOutputEq=" + str(output_eq is not None).lower() + ";\n" +
        'inline constexpr char outputEqJsonHex[]="' + json.dumps(output_eq or [], ensure_ascii=False).encode("utf-8").hex() + '";\n' +
        'inline constexpr char eqContractJsonHex[]="' + json.dumps(eq_contract(), ensure_ascii=False).encode("utf-8").hex() + '";\n')
    model = json.loads(Path(__file__).with_name("model.json").read_text(encoding="utf-8"))
    if layout:
        model["layout"] = layout
    if reference:
        model["model"] = reference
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
    for key in ("stripScales", "stripOptions"):
        if key in data:
            model[key] = data[key]
    if program is not None:
        model["program"] = program
    if output_eq is not None:
        model["outputEq"] = output_eq
    for i, strip in enumerate(model["inputs"] + model["outputs"]):
        strip["first"] = data["first"][i]
        strip["settings"] = data["strips"][i]
        if i < inputs:
            strip["cue"] = bool(strip["settings"][10])
            strip["effects"][1]["bypass"] = not strip["settings"][7]
    (folder / "model.json").write_text(json.dumps(model, indent=2), encoding="utf-8")
