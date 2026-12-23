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


def studio_controls(inputs, program):
    sliders = {"", "dial", "vertical", "horizontal"}
    dynamics = sliders | {"number"}
    fixed = {""}
    controls = {}
    for strip in range(inputs + 2):
        prefix = f"s{strip}."
        for key in ("probe", "meters", "reset", "mute"):
            controls[prefix + key] = fixed
        controls[prefix + "level"] = sliders
        if strip >= inputs:
            for key in ("air", "presence", "bass"):
                controls[prefix + key] = sliders
            continue
        controls[prefix + "gain"] = sliders
        controls[prefix + "cue"] = fixed
        chain = program[strip] if program is not None else [(0, 1), (1, 1)]
        compressor = 0
        for kind, live, *_ in chain:
            if kind == 0 and live:
                for key in ("air", "presence", "body", "bass"):
                    controls[prefix + key] = sliders
            elif kind == 1 and live:
                controls[prefix + "filter"] = fixed
                for key in ("frequency", "resonance"):
                    controls[prefix + key] = sliders
            elif kind == 2:
                effect = f"{prefix}c{compressor}."
                controls[effect + "enabled"] = fixed
                for band in ("low", "mid", "high"):
                    controls[effect + band + ".bypass"] = fixed
                    for key in ("thresholdDb", "slopeBelow", "slopeAbove", "attackMs", "releaseMs"):
                        controls[effect + band + "." + key] = dynamics
                compressor += 1
    return controls


def validate_layout(layout, inputs, program):
    if type(layout) is not dict or set(layout) - {"verticalEq", "labels", "columnLabels", "columnOrder", "studio", "console", "arrangement", "touchosc"}:
        raise ValueError("Présentation Mixer invalide")
    if "console" in layout and layout["console"] is not True:
        raise ValueError("Gabarit de console invalide")
    if "arrangement" in layout and (layout.get("console") is not True or layout["arrangement"] not in ("mix", "eq", "compression")):
        raise ValueError("Disposition de console invalide")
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

    studio = layout.get("studio", {})
    if type(studio) is not dict:
        raise ValueError("Disposition du studio invalide")
    controls = studio_controls(inputs, program) if studio else {}
    occupied = set()
    for key, cell in studio.items():
        if key not in controls:
            raise ValueError(f"Commande du studio absente du modèle : {key}")
        if type(cell) is not list or len(cell) not in (3, 4):
            raise ValueError(f"Case du studio invalide : {key}")
        col, row, kind = cell[:3]
        if (type(col) is not int or type(row) is not int or not 0 <= col < (2 if layout.get("console") else 8) or not 0 <= row < 2048
                or type(kind) is not str or kind not in controls[key]):
            raise ValueError(f"Position ou forme du studio invalide : {key}")
        if len(cell) == 4:
            style = cell[3]
            if type(style) is not dict or set(style) - {"label", "color", "size", "font"}:
                raise ValueError(f"Présentation de commande invalide : {key}")
            label = style.get("label", "–")
            color = style.get("color", "#000000")
            if (type(label) is not str or not 1 <= len(label) <= 24 or not label.isprintable()
                    or type(color) is not str or not re.fullmatch(r"#[a-fA-F0-9]{6}", color)
                    or style.get("size", "normal") not in ("small", "normal", "large")
                    or type(style.get("font", 12)) is not int or style.get("font", 12) not in (11, 12, 14, 16)):
                raise ValueError(f"Présentation de commande invalide : {key}")
        strip, section, *_ = key.split(".")
        group = "compression" if key.count(".") > 1 else (
            "filter" if layout.get("console") and section in ("filter", "frequency", "resonance") else "mixer")
        location = (group, strip if layout.get("console") else "", col, row)
        if location in occupied:
            raise ValueError("Deux commandes du studio occupent la même case")
        occupied.add(location)

    if "touchosc" in layout:
        validate_touchosc(layout["touchosc"], studio_controls(inputs, program))


def validate_touchosc(layout, controls):
    if (type(layout) is not dict or set(layout) - {"width", "height", "items", "decorations", "color"}
            or not {"width", "height", "items", "decorations"} <= set(layout)):
        raise ValueError("Maquette TouchOSC invalide")
    width, height = layout["width"], layout["height"]
    if not within([width, height], [(1, 8192)] * 2):
        raise ValueError("Taille de la page TouchOSC invalide")

    def color(value):
        return type(value) is str and re.fullmatch(r"#[a-fA-F0-9]{6}", value)

    def frame(value):
        return (type(value) is list and within(value, [(0, width), (0, height), (1, width), (1, height)])
                and value[0] + value[2] <= width and value[1] + value[3] <= height)

    if "color" in layout and not color(layout["color"]):
        raise ValueError("Couleur de la page TouchOSC invalide")
    items, decorations = layout["items"], layout["decorations"]
    if type(items) is not dict or not items or type(decorations) is not list or len(decorations) > 512:
        raise ValueError("Commandes ou décors TouchOSC invalides")
    for key, item in items.items():
        if (key not in controls or type(item) is not dict or set(item) - {"frame", "shape", "color", "inverted"}
                or type(item.get("shape")) is not str or item["shape"] not in controls[key]
                or not frame(item.get("frame")) or ("color" in item and not color(item["color"]))):
            raise ValueError(f"Commande TouchOSC invalide : {key}")
        min_width, min_height = (136, 60) if key.endswith(".probe") else (32, 30)
        if item["frame"][2] < min_width or item["frame"][3] < min_height:
            raise ValueError(f"Cadre TouchOSC trop petit pour {key}")
        if "inverted" in item and (item["inverted"] is not True or item["shape"] not in ("horizontal", "vertical")):
            raise ValueError(f"Inversion réservée à un fader TouchOSC : {key}")
    for item in decorations:
        if (type(item) is not dict or set(item) - {"frame", "text", "font", "color"} or not frame(item.get("frame"))
                or ("text" in item and (type(item["text"]) is not str or not item["text"].isprintable()
                                        or not 1 <= len(item["text"].encode("utf-16-le")) // 2 <= 160))
                or ("font" in item and not within([item["font"]], [(1, 96)]))
                or ("color" in item and not color(item["color"]))):
            raise ValueError("Décor TouchOSC invalide")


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


def write_touchosc_header(folder, layout):
    # Encode label bytes as C++ string literals, never as expressions.
    def text(value):
        return 'QString::fromUtf8("' + "".join(f"\\x{b:02x}" for b in value.encode("utf-8")) + '")'

    def color(value):
        return f'QColor("{value}")' if value else "QColor()"

    def rect(frame):
        return "QRectF(" + ", ".join(str(value) for value in frame) + ")"

    body = "return {};"
    if layout:
        controls = [
            f'{{"{key}", {{{rect(item["frame"])}, "{item["shape"]}", '
            f'{color(item.get("color"))}, {str(item.get("inverted", False)).lower()}}}}}'
            for key, item in layout["items"].items()
        ]
        decorations = [
            f'{{{rect(item["frame"])}, {text(item.get("text", ""))}, '
            f'{int(item.get("font", 14) + .5)}, {color(item.get("color"))}}}'
            for item in layout["decorations"]
        ]
        body = (
            f'return {{QSizeF({layout["width"]}, {layout["height"]}), {color(layout.get("color"))},'
            " {\n" + ",\n".join(controls) + "\n}, {\n" + ",\n".join(decorations) + "\n}};"
        )
    (folder / "TouchOscProfile.h").write_text(
        "#pragma once\ninline Mixer::TouchOscLayout compiledTouchOsc() {\n" + body + "\n}\n", encoding="utf-8"
    )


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
    validate(data)
    inputs = len(data["first"]) - 2
    program = data.get("program")
    validate_layout(layout, inputs, program)
    # User labels stay UTF-8 data, even when they contain C++ punctuation or escape sequences.
    write_touchosc_header(folder, layout.get("touchosc"))
    layout_hex = json.dumps({key: value for key, value in layout.items() if key != "touchosc"},
                            ensure_ascii=False).encode("utf-8").hex()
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
        'inline constexpr char layoutJsonHex[]="' + layout_hex + '";\n')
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
    for i, strip in enumerate(model["inputs"] + model["outputs"]):
        strip["first"] = data["first"][i]
        strip["settings"] = data["strips"][i]
        if i < inputs:
            strip["cue"] = bool(strip["settings"][10])
            strip["effects"][1]["bypass"] = not strip["settings"][7]
    (folder / "model.json").write_text(json.dumps(model, indent=2), encoding="utf-8")
