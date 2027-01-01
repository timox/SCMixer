"""Validate the exported model (scmixer.mixer.v3) before generating the build data.

The workflow may receive a JSON edited by hand: this file mirrors the engine's checks on the graph and the
layout. SynthDef names and variant formulas are checked again by the engine (engine/tools/portable-sc.mjs).
"""
import base64
import binascii
import hashlib
import json
import math
import re
import struct
import subprocess
import zlib
from pathlib import Path

HERE = Path(__file__).resolve().parent
DEFAULT_MODEL = HERE / "default-model.json"
KNOBS = {"classic", "ticks", "cap", "drag", "arc", "dots", "needle", "blade", "machined", "halo", "slider", "column", "center"}
FADERS = {"classic", "wide", "bars", "slim", "led", "console", "fill", "hslim", "hled", "hconsole", "hblade", "marker"}
SWITCHES = {"slide", "lamp", "segments", "key", "rocker", "power"}
SCALES = {"small", "normal", "medium", "large"}
SIZES = {"small", "wide", "huge"}
COLOR = re.compile(r"#[0-9a-f]{6}")
KEY = re.compile(r"[A-Za-z][A-Za-z0-9]*(\.[A-Za-z0-9]+){0,2}")
FIXED_FAMILIES = re.compile(r"band|output\.(?!mix$).*")
EXECUTOR_OPS = {"input", "laneTap", "laneSum", "laneSelect", "laneMeter"}
LIMITS = dict(lanes=128, ops=256, buses=64, defs=512, width=16, channel=256)


def printable(value, limit):
    return (type(value) is str and value == value.strip() and 1 <= len(value) <= limit and value.isprintable())


def number(value):
    return type(value) in (int, float) and math.isfinite(value)


def fail(message):
    raise ValueError(message)


def validate_graph(graph):
    if type(graph) is not dict or graph.get("format") != "scmixer.graph.v1":
        fail("Graphe portable attendu (scmixer.graph.v1)")
    if "host" in graph:
        fail("Graphe VST3 : le générateur standalone ne traite pas les bus hôte.")
    lanes, defs, order = graph.get("lanes"), graph.get("defs"), graph.get("order")
    if type(lanes) is not list or not 1 <= len(lanes) <= LIMITS["lanes"]:
        fail("Couloirs du graphe invalides")
    if type(defs) is not list or len(defs) > LIMITS["defs"]:
        fail("SynthDefs du graphe invalides")
    for d in defs:
        if (type(d) is not dict or type(d.get("name")) is not str or type(d.get("width")) is not int
                or not 1 <= d["width"] <= LIMITS["width"]):
            fail("SynthDef du graphe invalide")
    ids = [lane.get("id") if type(lane) is dict else None for lane in lanes]
    if any(type(i) is not str or not re.fullmatch(r"[A-Za-z0-9_-]{1,80}", i) for i in ids):
        fail("Identifiants de couloir invalides")
    known = set(ids)
    if len(known) != len(ids):
        fail("Identifiants de couloir invalides")
    if type(order) is not list or len(order) != len(ids):
        fail("Ordre de calcul du graphe invalide")
    # Verify the exported order, rather than computing a second plan.
    positions = {}
    for position, lane_id in enumerate(order):
        if type(lane_id) is not str or lane_id not in known or lane_id in positions:
            fail("Ordre de calcul du graphe invalide")
        positions[lane_id] = position
    sources = 0
    used, written = set(), set()
    for lane in lanes:
        label = lane["id"]
        if lane.get("kind") not in ("source", "bus", "output"):
            fail(f"{label} : type de couloir inconnu")
        width = lane.get("width")
        if type(width) is not int or not 1 <= width <= LIMITS["width"]:
            fail(f"{label} : largeur invalide")
        if not printable(lane.get("name"), 80):
            fail(f"{label} : nom invalide")
        buses = lane.get("busCount")
        if type(buses) is not int or not 0 <= buses <= LIMITS["buses"]:
            fail(f"{label} : bus internes invalides")
        if lane["kind"] == "source":
            sources += 1
            inputs = lane.get("inputs")
            # A source that is an audio file, chosen in the portable: no physical input.
            file = lane.get("file")
            if file is not None:
                if type(file) is not dict or not {"loop"} <= set(file) <= {"loop", "link"} or type(file["loop"]) is not bool or ("link" in file and type(file["link"]) is not bool) or (file.get("link") and width not in (1,2)) or inputs:
                    fail(f"{label} : source fichier invalide")
                inputs = []
            elif (type(inputs) is not list or len(inputs) != width
                    or any(type(c) is not int or not 1 <= c <= LIMITS["channel"] for c in inputs)):
                fail(f"{label} : entrées physiques invalides")
            if used & set(inputs) or len(set(inputs)) != len(inputs):
                fail(f"{label} : entrées physiques partagées avec une autre source")
            used |= set(inputs)
        sidechain = lane.get("sidechain")
        if sidechain is not None:
            if type(sidechain) is not str or sidechain not in positions:
                fail(f"{label} : commande externe inconnue")
            if positions[sidechain] >= positions[label]:
                fail(f"{label} : commande externe {sidechain} calculée trop tard")
        ops = lane.get("ops")
        if type(ops) is not list or len(ops) > LIMITS["ops"]:
            fail(f"{label} : programme invalide")
        for op in ops:
            if type(op) is not dict or type(op.get("kind")) is not str:
                fail(f"{label} : opération invalide")
            for field in ("bus", "left", "right", "low", "high"):
                if field in op and (type(op[field]) is not int or not 0 <= op[field] <= buses):
                    fail(f"{label} : bus d’opération invalide")
            args = op.get("args", {})
            if type(args) is not dict or any(not re.fullmatch(r"[A-Za-z][A-Za-z0-9]{0,63}", k) or not number(v)
                                             for k, v in args.items()):
                fail(f"{label} : arguments invalides pour {op['kind']}")
            if op["kind"] == "laneRecord":
                fail(f"{label} : enregistrement non disponible dans le portable")
            if op["kind"] not in EXECUTOR_OPS:
                # A stereo output stage may run in a wider source lane (first two channels).
                if type(op.get("def")) is not int or not 0 <= op["def"] < len(defs) or defs[op["def"]]["width"] > width:
                    fail(f"{label} : SynthDef d’opération invalide")
        for band in lane.get("bands", []):
            gain = band.get("gain") if type(band) is dict else None
            if (type(gain) is not dict or not printable(band.get("name"), 80) or type(band.get("bus")) is not int
                    or not 0 < band["bus"] <= buses or type(gain.get("op")) is not int
                    or not 0 <= gain["op"] < len(ops) or gain.get("control") not in ("leftGain", "rightGain")):
                fail(f"{label} : bande invalide")
        for dest in lane.get("destinations", []):
            if type(dest) is not dict or not number(dest.get("levelDb", 0)) or type(dest.get("mute", False)) is not bool:
                fail(f"{label} : destination invalide")
            if "physical" in dest:
                if (type(dest["physical"]) is not int or type(dest.get("width")) is not int
                        or not 1 <= dest["physical"] <= LIMITS["channel"] or not 1 <= dest["width"] <= LIMITS["width"]):
                    fail(f"{label} : sortie physique invalide")
                channels = set(range(dest["physical"], dest["physical"] + dest["width"]))
                if written & channels:
                    fail(f"{label} : sortie physique partagée avec une autre destination")
                written |= channels
            else:
                target = dest.get("lane")
                if type(target) is not str or target not in positions:
                    fail(f"{label} : destination inconnue")
                if positions[label] >= positions[target]:
                    fail(f"{label} : doit être calculé avant sa destination {target}")
    if not sources:
        fail("Le graphe ne contient aucune source")
    return sources


def families(graph):
    """Families of the graph and their settings, as engine/src/session/portable-graph.js (graphCatalog)."""
    found = {}
    for lane in graph["lanes"]:
        for op in lane["ops"]:
            if "family" not in op:
                continue
            params = found.setdefault(op["family"], set())
            params.update(c["control"] for c in op.get("controls", []))
    inserted = {op["family"] for lane in graph["lanes"] for op in lane["ops"] if op.get("inserted") and "family" in op}
    for family, params in found.items():
        if family in inserted:
            params.add("active")
    if "mix" in found:
        found["mix"].add("cue")
    if "output.mix" in found:
        found["output.mix"].add("mute")
    if any(lane.get("bands") for lane in graph["lanes"]):
        found["band"] = {"level"}
    return found


def grid_params(graph):
    """Settings placed in the grid of each panel, True for a knob: gridParams of engine/src/session/portable-layout.js."""
    foot = {"mix.mute", "mix.cue", "output.mix.mute", "mix.volume", "output.mix.mixVolume"}
    found = {}
    for lane in graph["lanes"]:
        for op in lane["ops"]:
            family = op.get("family")
            if family is None or family == "output.eq":
                continue
            for control in op.get("controls", []):
                key = f"{family}.{control['control']}"
                if key not in foot and not (op.get("inserted") and control["control"] == "active"):
                    found.setdefault(family, {})[key] = control.get("type") != "boolean"
    return found


def block_keys(graph):
    """Strips, buses, outputs and bands of the pages: blockKeys of engine/src/session/portable-layout.js."""
    ranks = {"s": 0, "o": 0}
    keys = set()
    for lane in graph["lanes"]:
        kind = "s" if lane["kind"] == "source" else "o"
        key = f"{kind}{ranks[kind]}"
        ranks[kind] += 1
        keys.add(key)
        keys.update(f"{key}.b{index}" for index in range(len(lane.get("bands", []))))
    return keys


def between(value, low, high):
    return type(value) is int and low <= value <= high


def valid_point(value):
    return printable(value, 1024) and re.fullmatch(r"end|(?:op|entry):.+", value) is not None


def operation_point(op):
    return "op:" + op.get("sumId", op.get("id", ""))


def point_addresses(lane, host=False):
    """Stable measure IDs resolve only against the current graph; ranks are executor-local addresses."""
    points = {"end": -1}
    if lane["kind"] != "source" or host:
        points["entry:" + lane["id"]] = 256
    for band in lane.get("bands", []):
        points["entry:" + band["id"]] = 256 + band["bus"]
    for i, op in enumerate(lane["ops"]):
        if (op["kind"] in ("input", "laneSum") or (op["kind"] == "laneTap" and op.get("sumId"))
                or (op["kind"] != "laneSplit" and op.get("family"))):
            key = operation_point(op)
            if key == "op:" or key in points:
                fail(f"Identifiant de mesure absent ou ambigu : {key}")
            points[key] = i
    return points


def valid_element(key, element, widest):
    """Text, meter or surface with two axes added to a table (elements of portable-layout.js)."""
    if not re.fullmatch(r"#[1-9][0-9]{0,2}", key) or type(element) is not dict:
        return False
    span = element.get("span", [1, 1])
    if type(span) is not list or len(span) != 2 or not between(span[0], 1, widest) or not between(span[1], 1, 8):
        return False
    kind = element.get("kind", "text")
    if kind == "text":
        return (set(element) <= {"text", "span", "align"} and printable(element.get("text"), 120)
                and element.get("align", "left") in ("left", "center", "right"))
    if "lane" in element and (type(element["lane"]) is not str or not re.fullmatch(r"[so][0-9]{1,3}", element["lane"])):
        return False
    if kind == "link-player":
        return set(element) <= {"kind","lane","span"} and "lane" in element
    if kind == "spectrogram":
        return set(element) <= {"kind", "lane", "at", "span"} and valid_point(element.get("at", "end"))
    if kind == "meter":
        return (set(element) <= {"kind", "lane", "at", "shape", "span"} and valid_point(element.get("at", "end"))
                and element.get("shape", "bars") in ("bars", "leds", "needle", "numeric", "peak", "signal", "clip"))
    if kind == "control":
        return (set(element) <= {"kind", "lane", "op", "control", "render", "shape", "span"}
                and type(element.get("control")) is str and KEY.fullmatch(element["control"])
                and element.get("render") in ("knob", "fader", "switch")
                and type(element.get("shape", "classic")) is str
                and element.get("shape", "slide" if element["render"] == "switch" else "classic") in (KNOBS if element["render"] == "knob" else SWITCHES if element["render"] == "switch" else FADERS)
                and ("op" not in element or printable(element["op"], 512)))
    return (kind == "pad" and set(element) <= {"kind", "lane", "x", "y", "text", "span"}
            and ("text" not in element or printable(element["text"], 120))
            and all(type(element.get(axis)) is str and KEY.fullmatch(element[axis]) for axis in "xy"))


def lanes_by_key(graph):
    ranks, lanes = {"s": 0, "o": 0}, {}
    for lane in graph["lanes"]:
        kind = "s" if lane["kind"] == "source" else "o"
        lanes[f"{kind}{ranks[kind]}"] = lane
        ranks[kind] += 1
    return lanes


def check_elements(table, graph, page, panel=None):
    """Lanes and controls of the meters and surfaces: checkElements of portable-layout.js."""
    lanes, known = lanes_by_key(graph), families(graph)
    turned = {key for keys in grid_params(graph).values() for key, knob in keys.items() if knob}
    turned |= {f"{family}.{name}" for family, name in (("mix", "volume"), ("output.mix", "mixVolume")) if family in known}
    switched = {f"{op['family']}.{c['control']}"
                for lane in graph["lanes"] for op in lane["ops"] if op.get("family") and op["family"] != "output.eq"
                for c in op.get("controls", []) if c.get("type") == "boolean" and c["control"] in op.get("args", {})}
    switched |= {f"{op['family']}.active" for lane in graph["lanes"] for op in lane["ops"]
                 if op.get("inserted") and op.get("family") and op["family"] != "output.eq"}
    for element in table.get("elements", {}).values():
        if "kind" not in element:
            continue
        lane = element.get("lane")
        if lane not in lanes if page else lane is not None or "at" in element:
            fail("Couloir d’un vumètre ou d’une surface invalide")
        if element["kind"] == "link-player":
            if not page or not lanes[lane].get("file",{}).get("link") or lanes[lane]["width"]>2 or graph.get("host"):
                fail("La brique Lecteur Link Audio exige une source fichier Link mono ou stéréo existante")
        if element["kind"] == "control":
            key = element["control"]
            family, _, argument = key.rpartition(".")
            toggle = element["render"] == "switch"
            if toggle:
                if key not in switched:
                    fail(f"Commande liée : interrupteur absent : {key}")
                if page:
                    target = next((op for op in lanes[lane]["ops"] if op.get("id") == element.get("op")), None)
                    if not target or target.get("family") != family or not (
                            target.get("inserted") if argument == "active" else argument in target.get("args", {})
                            and any(c["control"] == argument and c.get("type") == "boolean" for c in target.get("controls", []))):
                        fail("Commande liée : étape ou interrupteur absent du couloir")
                elif "op" in element or family != panel or argument == "active":
                    fail("Le contournement lié désigne une étape exacte dans un onglet")
            elif key == "band.level":
                if not page or not any(band.get("id") == element.get("op") and element.get("op")
                                       for band in lanes[lane].get("bands", [])):
                    fail("Commande liée : branche absente du couloir choisi")
            elif key not in turned:
                fail(f"Commande liée : réglage continu absent : {key}")
            elif page:
                target = next((op for op in lanes[lane]["ops"] if op.get("id") == element.get("op")), None)
                if not target or target.get("family") != family or argument not in target.get("args", {}):
                    fail("Commande liée : étape ou argument absent du couloir")
            elif "op" in element or family != panel:
                fail("Une commande liée de panneau suit son traitement")
        for axis in "xy" if element["kind"] == "pad" else "":
            family = element[axis].rpartition(".")[0]
            if element[axis] not in turned or (page and family not in {op.get("family") for op in lanes[lane]["ops"]}):
                fail(f"Réglage de surface invalide : {element[axis]}")


def valid_table(table, keys, columns, cell, size):
    """Columns, placed settings, elements added to the table and sizes of the lines of a panel or of a page."""
    cells, elements = table.get("cells", {}), table.get("elements", {})
    widest = table.get("columns", 4 if columns == 8 else min(columns, len(keys)))
    if type(elements) is not dict or not type(widest) is int:
        return False
    if not all(valid_element(key, element, widest) for key, element in elements.items()):
        return False
    keys = set(keys) | set(elements)
    return (between(table.get("columns", 1), 1, columns) and type(cells) is dict
            and all(key in keys and between(at, 0, cell) for key, at in cells.items())
            and all(type(sizes) is dict and all(re.fullmatch(r"0|[1-9][0-9]{0,2}", line) and between(room, 8, size)
                                                for line, room in sizes.items())
                    for sizes in (table.get("rowHeights", {}), table.get("columnWidths", {}))))


def check_blocks(bricks, graph, tabs):
    keys = block_keys(graph)
    theme = bricks.get("theme", {})
    if type(theme) is not dict or (theme and (
            set(theme) != {"name", "font", "text", "accent", "surface", "track"}
            or not printable(theme["name"], 48) or not printable(theme["font"], 96)
            or any(type(theme[k]) is not str or not COLOR.fullmatch(theme[k]) for k in ("text","accent","surface","track")))):
        fail("Thème du portable invalide")
    stacks = bricks.get("stacks", {})
    if type(stacks) is not dict or any(key not in keys or type(order) is not list or len(order) > 512
            or any(type(item) is not str or not re.fullmatch(r"level|mix|step:.+|probe:(?:end|(?:op|entry):.+)", item) for item in order)
            or len(set(order)) != len(order) for key, order in stacks.items()):
        fail("Ordre de tranche invalide")
    modes = bricks.get("probeModes", {})
    if type(modes) is not dict or any(key not in lanes_by_key(graph) or type(row) is not dict
            or any(not valid_point(at) or mode not in ("spectrogram", "spectrum", "meter")
                   for at, mode in row.items()) for key, row in modes.items()):
        fail("Affichage des sondes invalide")
    blocks, pages = bricks.get("blocks", {}), bricks.get("pages", {})
    if type(blocks) is not dict or type(pages) is not dict:
        fail("Tranches ou onglets du portable invalides")
    for key, block in blocks.items():
        if (key not in keys or type(block) is not dict or set(block) - {"label", "color", "tab"}
                or ("tab" in block and ("." in key or not between(block["tab"], 0, len(tabs))))
                or ("label" in block and (re.fullmatch(r"s[0-9]+", key) or not printable(block["label"], 64)))
                or ("color" in block and (type(block["color"]) is not str or not COLOR.fullmatch(block["color"])))):
            fail(f"Titre ou couleur de {key} invalide")
    file_bricks=[element["lane"] for table in pages.values() for element in table.get("elements",{}).values() if element.get("kind")=="link-player"]
    if len(set(file_bricks))!=len(file_bricks):fail("Une source Link ne peut avoir qu’une brique lecteur")
    for page, table in pages.items():
        if (not re.fullmatch(r"[0-9]|1[0-9]|2[0-4]", page) or int(page) > len(tabs) or type(table) is not dict
                or set(table) - {"columns", "cells", "rowHeights", "columnWidths", "spans", "elements", "selector"}
                or not valid_table(table, keys, 24, 1023, 1200)):
            fail(f"Tableau de l’onglet {page} invalide")
        if "selector" in table:
            selector = table["selector"]
            if (type(selector) is not list or len(selector) < 2
                    or any(type(key) is not str or key not in keys
                           or blocks.get(key.split(".")[0], {}).get("tab", 0) != int(page) for key in selector)
                    or len(set(selector)) != len(selector)):
                fail(f"Sélecteur de tranches invalide dans l’onglet {page}")
        check_elements(table, graph, True)
        spans = table.get("spans", {})
        if type(spans) is not dict or any(key not in keys or type(span) is not list or len(span) != 2
                                          or not all(between(side, 1, 4) for side in span)
                                          or span[0] > table.get("columns", min(24, len(keys))) for key, span in spans.items()):
            fail(f"Cases occupées de l’onglet {page} invalides")


def check_shapes(shapes, graph):
    """Shape of single settings: knob, fader or switch as portable-graph.js (graphCatalog) presents them."""
    grid = {key: "knob" if knob else "switch" for keys in grid_params(graph).values() for key, knob in keys.items()}
    kinds = {f"{family}.{control}": "switch" for family, keys in families(graph).items() for control in keys} | grid
    kinds |= {key: "fader" for key in ("mix.volume", "output.mix.mixVolume", "band.level") if key in kinds}
    allowed = dict(knob=KNOBS, fader=FADERS, switch=SWITCHES)
    if type(shapes) is not dict or any(key not in kinds or key.startswith("output.eq.") or type(shape) is not str
                                       or shape not in allowed[kinds[key]] for key, shape in shapes.items()):
        fail("Forme d’un réglage invalide")


def control_names(graph):
    """Names of the settings in a control map: same rule as controlNames (portable-layout.js) and stableName."""
    for lane in graph["lanes"]:
        yield f"{lane['id']}:@mute"
        yield from (f"{lane['id']}:{d['lane']}:mute" for d in lane.get("destinations", []) if d.get("lane"))
        for op in lane["ops"]:
            yield f"{op.get('id')}:@bypass"
            yield from (f"{op.get('id')}:{control}" for control in op.get("args", {}))


def check_control(control, graph):
    """MIDI and OSC engines of the base, and what differs from the generated map (controlSchema of portable-layout.js)."""
    if type(control) is not dict or set(control) - {"engines", "device", "port", "reply", "map"}:
        fail("Contrôleurs du portable invalides")
    if not unique_keys(control.get("engines", []), ("midi", "osc")) or not between(control.get("port", 9000), 1024, 65535):
        fail("Moteurs MIDI ou OSC invalides")
    if type(control.get("device", False)) is not bool or (control.get("device") and "midi" not in control.get("engines", [])):
        fail("Le périphérique MIDI demande le moteur MIDI")
    if "reply" in control:
        reply = control["reply"]
        if (type(reply) is not dict or set(reply) != {"host", "port"} or type(reply["host"]) is not str
                or not re.fullmatch(r"[A-Za-z0-9.-]{1,120}", reply["host"]) or not between(reply["port"], 1, 65535)):
            fail("Retour OSC invalide")
    rows = control.get("map", {})
    if type(rows) is not dict or (rows and set(rows) - set(control_names(graph))):
        fail("Carte de contrôle : réglage absent du modèle")

    def midi(link):
        return link is None or (
            type(link) is dict and set(link) == {"type", "channel", "number", "mode"}
            and link["type"] in ("cc", "note", "bend") and link["mode"] in ("absolute", "toggle", "momentary", "relative")
            and between(link["channel"], 1, 16) and between(link["number"], 0, 127)
            and (link["mode"] != "relative" or link["type"] == "cc") and (link["type"] != "bend" or link["number"] == 0))

    def osc(path):
        return (type(path) is str and len(path) <= 200 and re.fullmatch(r"(/[A-Za-z0-9_.-]+)*", path)
                and not path.startswith("/mx/"))

    if any(type(row) is not dict or set(row) - {"midi", "osc"} or not midi(row.get("midi")) or not osc(row.get("osc", ""))
           for row in rows.values()):
        fail("Carte de contrôle : message MIDI ou adresse OSC invalide")


def probe_points(graph, layout):
    """Operations measured on the way of a lane, as (lane, operation): checkProbes of portable-layout.js. Spectra and added
    meters share a measure. The order is the one of MixerSurface.h (lanes of the graph, then operations). The end of a lane
    is always measured."""
    bricks = layout.get("interface", {})
    chosen = bricks.get("probes", {})
    if type(chosen) is not dict:
        fail("Mesures du portable invalides")

    def meters(table):
        for element in table.get("elements", {}).values():
            if element.get("kind") in ("meter", "spectrogram"):
                yield element
            elif element.get("kind") == "group":
                yield from meters(element["table"])

    panels = {family for family, style in bricks.get("dsp", {}).items() if list(meters(style))}
    placed = [e for page in bricks.get("pages", {}).values() for e in meters(page)]
    points, lanes = [], lanes_by_key(graph)
    for index, (key, lane) in enumerate(lanes.items()):
        wanted = chosen.get(key, [])
        available = point_addresses(lane, graph.get("host"))
        if (type(wanted) is not list or any(not valid_point(at) for at in wanted)
                or len(set(wanted)) != len(wanted)):
            fail(f"Mesures de {lane['name']} invalides")
        wanted = set(wanted) | {e.get("at", "end") for e in placed if e.get("lane") == key or e.get("laneId") == lane["id"]} | {
            operation_point(op) for op in lane["ops"] if op.get("family") in panels}
        for at in wanted | set(bricks.get("probeModes", {}).get(key, {})):
            if at not in available:
                fail(f"{lane['name']} : point de mesure absent : {at}")
        points.extend((index, at) for at in sorted(available[point] for point in wanted if point != "end"))
        for block, bus in [(key, 0)] + [(f"{key}.b{i}", b["bus"]) for i, b in enumerate(lane.get("bands", []))]:
            steps = {"step:" + op["id"] for op in lane["ops"] if op.get("family") and op["bus"] == bus}
            for item in bricks.get("stacks", {}).get(block, []):
                if item in ("mix", "level") or item in steps:
                    continue
                address = available.get(item[6:]) if item.startswith("probe:") else None
                if address is not None:
                    point_bus = address - 256 if address >= 256 else lane["ops"][address]["bus"] if address >= 0 else 0
                    if point_bus == bus:
                        continue
                fail(f"Élément de tranche absent : {item}")
    if set(chosen) - set(lanes) or len(points) > 32:
        fail("Mesures du portable invalides")
    return points


def unique_keys(value, allowed):
    return (type(value) is list and all(type(key) is str and key in allowed for key in value)
            and len(set(value)) == len(value))


def text_style(style):
    """Scale of the controls, size and place of their labels: same fields for the whole console and for a family."""
    size = style.get("labelSize", 12)
    return (style.get("scale", "normal") in SCALES and style.get("labelPlace", "above") in ("above", "below")
            and type(size) is int and 9 <= size <= 24
            and style.get("switch", "slide") in SWITCHES and style.get("names", "name") in ("name", "id"))


def stored_values(graph):
    """Every setting of the catalog with the value the graph holds for it, wherever the executor reads it: argument of
    a step, its bypass, a mute, the Cue send or the gain of a branch. Same places as portable-values.js."""
    cue = next((lane["id"] for lane in graph["lanes"] if lane.get("outputId") == "cue"), None)
    for lane in graph["lanes"]:
        for op in lane["ops"]:
            family = op.get("family")
            if family is None:
                continue
            if op.get("inserted"):
                yield f"{family}.active", float(not op.get("bypass"))
            for control in op.get("controls", []):
                if not (op.get("inserted") and control["control"] == "active"):
                    yield f"{family}.{control['control']}", op["args"].get(control["control"], math.nan)
            if family in ("mix", "output.mix"):
                yield f"{family}.mute", float(bool(lane.get("mute")))
        for send in lane.get("destinations", []):
            if lane["kind"] == "source" and cue is not None and send.get("lane") == cue:
                yield "mix.cue", float(not send.get("mute"))
        for band in lane.get("bands", []):
            yield "band.level", lane["ops"][band["gain"]["op"]].get("args", {}).get(band["gain"]["control"], math.nan)


def check_values(values, constants, graph):
    """Values chosen for the constants. The engine has already written them in the graph: a JSON edited by hand must
    not announce a value that the console does not compute."""
    if type(values) is not dict or any(key not in constants or not number(value) for key, value in values.items()):
        fail("Valeurs des constantes invalides")
    for key, stored in stored_values(graph):
        if key in values and not math.isclose(stored, values[key], rel_tol=1e-5, abs_tol=1e-5):
            fail(f"La valeur figée de {key} diffère de celle du graphe : réexportez le modèle depuis SCMixer")


def validate_layout(layout, graph, inputs, parameter_slots=None):
    if isinstance(layout, dict) and layout.get("interface", {}).get("presentationMode") == "explicit":
        # Explicit layout validation belongs to the engine contract. Do not
        # implement its element/routing/placement rules again in Python.
        command = HERE.parents[2] / "engine/tools/portable-layout-check.mjs"
        result = subprocess.run(["node", str(command)], input=json.dumps({
            "graph": graph, "layout": layout, "parameterSlots": parameter_slots,
        }, ensure_ascii=False), encoding="utf-8", capture_output=True)
        if result.returncode:
            fail("Présentation explicite refusée : " + result.stderr.strip())
        return

    if type(layout) is not dict or set(layout) - {"interface", "columnLabels", "columnOrder"}:
        fail("Présentation Mixer invalide")
    order = layout.get("columnOrder", list(range(inputs)))
    if type(order) is not list or any(type(index) is not int for index in order) or sorted(order) != list(range(inputs)):
        fail("Ordre des tranches invalide")
    columns = layout.get("columnLabels", {})
    if type(columns) is not dict or any(not re.fullmatch(r"0|[1-9][0-9]{0,2}", key) or int(key) >= inputs
                                        or not printable(label, 64) for key, label in columns.items()):
        fail("Libellés des tranches invalides")
    bricks = layout.get("interface", {})
    if type(bricks) is not dict or set(bricks) - {"knob", "fader", "probe", "tabs", "dsp", "constants", "labels", "sheets", "large", "values",
                                          "sizes", "scale", "labelSize", "labelPlace", "switch", "names", "blocks", "pages",
                                          "shapes", "probes", "control", "probeModes", "theme", "stacks"}:
        fail("Interface du portable invalide")
    if bricks.get("knob", "classic") not in KNOBS or bricks.get("fader", "classic") not in FADERS:
        fail("Variante de brique inconnue")
    if not text_style(bricks):
        fail("Taille des commandes ou des libellés invalide")
    if bricks.get("probe", "spectrogram") not in ("spectrogram", "spectrum"):
        fail("Variante de sonde inconnue")
    tabs = bricks.get("tabs", [])
    if (type(tabs) is not list or len(tabs) > 24 or len(set(map(str, tabs))) != len(tabs)
            or any(not printable(tab, 24) for tab in tabs)):
        fail("Onglets du portable invalides")
    check_blocks(bricks, graph, tabs)
    check_shapes(bricks.get("shapes", {}), graph)
    check_control(bricks.get("control", {}), graph)
    known = families(graph)
    grid = grid_params(graph)
    dsp = bricks.get("dsp", {})
    if type(dsp) is not dict:
        fail("Briques des traitements invalides")
    for family, style in dsp.items():
        if family not in known:
            fail(f"Traitement absent du modèle : {family}")
        if type(style) is not dict or set(style) - {"tab", "knob", "fader", "label", "color", "order", "scale", "labelSize",
                                                 "labelPlace", "columns", "cells", "rowHeights", "columnWidths",
                                                 "switch", "names", "elements"}:
            fail(f"Briques du traitement {family} invalides")
        if ("label" in style and not printable(style["label"], 64)) or (
                "color" in style and (type(style["color"]) is not str or not COLOR.fullmatch(style["color"]))):
            fail(f"Titre ou couleur du traitement {family} invalide")
        if "label" in style and family in ("band", "output.eq"):
            fail(f"Le traitement {family} n’a pas de titre de panneau")
        if not unique_keys(style.get("order", []), grid.get(family, {})):
            fail(f"Ordre des réglages de {family} invalide")
        if not text_style(style) or (family == "output.eq" and {"scale", "labelSize", "labelPlace", "switch", "names"} & set(style)):
            fail(f"Taille des commandes ou des libellés de {family} invalide")
        if {"columns", "rowHeights", "columnWidths", "elements"} & set(style) and not grid.get(family):
            fail(f"Colonnes de {family} invalides")
        if not valid_table(style, grid.get(family, {}), 8, 255, 400):
            fail(f"Cases de {family} invalides")
        check_elements(style, graph, False, family)
        tab = style.get("tab", 0)
        if (type(tab) is not int or not 0 <= tab <= len(tabs) or (tab and FIXED_FAMILIES.fullmatch(family))
                or style.get("knob", "classic") not in KNOBS or style.get("fader", "classic") not in FADERS):
            fail(f"Briques du traitement {family} invalides")
    constants = bricks.get("constants", [])
    params = {f"{family}.{key}" for family, keys in known.items() for key in keys}
    if (type(constants) is not list or any(type(key) is not str or not KEY.fullmatch(key) or key not in params
                                           for key in constants) or len(set(constants)) != len(constants)):
        fail("Constantes du portable invalides")
    check_values(bricks.get("values", {}), constants, graph)
    knobs = {key for keys in grid.values() for key, knob in keys.items() if knob}
    if not unique_keys(bricks.get("large", []), knobs):
        fail("Grandes commandes invalides")
    sizes = bricks.get("sizes", {})
    if type(sizes) is not dict or any(key not in knobs or key in bricks.get("large", []) or size not in SIZES
                                      for key, size in sizes.items()):
        fail("Tailles des commandes invalides")
    labels = bricks.get("labels", {})
    if type(labels) is not dict or any(key not in params or not printable(label, 48) for key, label in labels.items()):
        fail("Libellés des réglages invalides")
    if type(bricks.get("sheets", True)) is not bool:
        fail("Affichage des fiches invalide")
    probe_points(graph, layout)


EQ_CONTRACT = HERE.parents[2] / "engine/src/contract/portable-eq.json"


def eq_contract():
    path = EQ_CONTRACT if EQ_CONTRACT.is_file() else HERE / "portable-eq.json"
    return json.loads(path.read_text(encoding="utf-8"))


ICON_LIMIT = 40 * 1024


def decode_icon(value):
    if type(value) is not str or len(value) > 4 * ((ICON_LIMIT + 2) // 3):
        fail("L’icône doit être un fichier .ico de 40 Kio maximum")
    try:
        icon = base64.b64decode(value, validate=True)
    except (ValueError, binascii.Error) as error:
        raise ValueError("Encodage de l’icône invalide") from error
    if not 6 <= len(icon) <= ICON_LIMIT:
        fail("Taille de l’icône invalide")
    reserved, kind, count = struct.unpack_from("<HHH", icon)
    table_end = 6 + 16 * count
    if reserved or kind != 1 or not count or table_end > len(icon):
        fail("En-tête ICO invalide")
    for entry in range(count):
        size, offset = struct.unpack_from("<II", icon, 6 + 16 * entry + 8)
        if not size or offset < table_end or offset + size > len(icon):
            fail("Image ICO tronquée")
    return icon


def hex_json(value):
    return json.dumps(value, ensure_ascii=False, allow_nan=False).encode("utf-8").hex()


DEFAULT_NAME = "4x2 input from Mix - 2EQ - output Master and Cue"


# Compact form sent by SCMixer (POST /api/models/{id}/build): gzip of the minified export, in base64, so that the
# model fits in the 65,535 characters of a workflow_dispatch. Plain JSON stays accepted.
COMPACT = "scmixer.gz64:"
COMPACT_LIMIT = 4 * 1024 * 1024


def decode_payload(payload):
    text = payload.strip()
    if not text.startswith(COMPACT):
        return text
    try:
        packed = base64.b64decode(text[len(COMPACT):], validate=True)
        inflater = zlib.decompressobj(wbits=31)
        raw = inflater.decompress(packed, COMPACT_LIMIT)
        if inflater.unconsumed_tail or not inflater.eof:
            fail("Modèle compact tronqué ou trop volumineux")
        return raw.decode("utf-8")
    except (binascii.Error, zlib.error, UnicodeDecodeError):
        fail("Modèle compact illisible : relancez la compilation depuis SCMixer")


def generate(payload, folder, model_name="", require_export=False):
    """Validate the export, write Model.h and model.json in `folder`, and return the graph."""
    raw = decode_payload(payload) if payload else DEFAULT_MODEL.read_text(encoding="utf-8")
    data = json.loads(raw)
    if type(data) is not dict or data.get("format") != "scmixer.mixer.v3":
        fail("Le workflow attend un JSON exporté depuis le modèle SCMixer (scmixer.mixer.v3)")
    if data.get("deliveryTarget") == "vst3":
        fail("Modèle VST3 : le workflow standalone ne fabrique pas ce format.")
    if set(data) - {"format", "modelName", "model", "graph", "layout", "icon", "scmixerVersion", "parameterSlots"}:
        fail("Champ inconnu dans le modèle exporté")
    display_name = data.get("modelName", "")
    if type(display_name) is not str or (display_name and not printable(display_name, 120)):
        fail("Nom affiché du modèle invalide")
    reference = data.get("model")
    if require_export and reference is None:
        fail("Réexportez le modèle depuis SCMixer pour inclure ses révisions validées")
    if reference is not None and (type(reference) is not dict or set(reference) != {"id", "revision", "layoutRevision"}
            or any(type(value) is not str for value in reference.values())
            or not re.fullmatch(r"preset-[1-9][0-9]*", reference["id"])
            or any(not re.fullmatch(r"[a-f0-9]{64}", reference[key]) for key in ("revision", "layoutRevision"))):
        fail("Référence du modèle SCMixer invalide")
    source_version = data.get("scmixerVersion", "")
    if type(source_version) is not str or (source_version and
            not re.fullmatch(r"[0-9]{1,5}(?:\.[0-9]{1,5}){2,3}", source_version)):
        fail("Version de SCMixer invalide")
    icon = decode_icon(data["icon"]) if "icon" in data else None
    graph = data.get("graph")
    inputs = validate_graph(graph)
    layout = data.get("layout", {})
    parameter_slots = data.get("parameterSlots", [])
    validate_layout(layout, graph, inputs, parameter_slots)
    name = DEFAULT_NAME if not payload else "SCMixer DJ"
    if model_name:
        if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9 -]*", model_name):
            fail("Nom du modèle attendu : lettres ASCII, chiffres, espaces et tirets, début alphanumérique")
        name = model_name
    # User labels stay UTF-8 data, even when they contain C++ punctuation or escape sequences.
    (folder / "Model.h").write_text(
        "#pragma once\n"
        f"inline constexpr char modelName[]={json.dumps(name)};\n"
        f'inline constexpr char displayNameHex[]="{(display_name or name).encode("utf-8").hex()}";\n'
        f"inline constexpr char sourceScmixerVersion[]={json.dumps(source_version)};\n"
        f'inline constexpr char layoutJsonHex[]="{hex_json(layout)}";\n'
        f'inline constexpr char graphJsonHex[]="{hex_json(graph)}";\n'
        f'inline constexpr char parameterSlotsJsonHex[]="{hex_json(parameter_slots)}";\n'
        f'inline constexpr char eqContractJsonHex[]="{hex_json(eq_contract())}";\n', encoding="utf-8")
    model = dict(version="2.0.0", name=name, sampleRate=48000, frames="driver-or-user", graph=graph, layout=layout)
    if "parameterSlots" in data:
        model["parameterSlots"] = parameter_slots
    if display_name:
        model["displayName"] = display_name
    if reference:
        model["model"] = reference
    if source_version:
        model["scmixerVersion"] = source_version
    if icon:
        (folder / "portable.ico").write_bytes(icon)
        model["iconSha256"] = hashlib.sha256(icon).hexdigest()
    (folder / "model.json").write_text(json.dumps(model, indent=2, ensure_ascii=False), encoding="utf-8")
    return graph
