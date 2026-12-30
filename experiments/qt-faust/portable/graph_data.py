"""GraphData.h: tables of the portable graph read by Graph.h, from the exported graph and the Faust controls.

Each operation owns a contiguous run of values: the arguments the engine exported, then the controls its Faust
class reads that the model leaves at the SynthDef default. Bypass, volumes and sends are values too, so the
interface writes one atomic float per setting. Logical channels follow the physical ports in order, or the host buses.
"""
import json
import math
from bind_direct import TRANSPORT_SPECS

OP_KINDS = {"Input": 0, "Dsp": 1, "Split": 2, "Mix": 3, "Tap": 4, "Sum": 5, "Select": 6, "Meter": 7, "Skip": 8, "Sidechain": 9}
LANE_KINDS = {"source": 0, "bus": 1, "output": 2}
HOST_LANE_KIND = 3
HOST_OUTPUT_KIND = 4


def runs(channels):
    """Contiguous runs of one-based physical channels, in the source's order."""
    out = []
    for ch in channels:
        if out and out[-1][0] + out[-1][1] == ch:
            out[-1][1] += 1
        else:
            out.append([ch, 1])
    return out


def c_string(value):
    return json.dumps(value, ensure_ascii=False) if value is not None else "nullptr"


def c_float(value):
    value = float(value)
    if not math.isfinite(value):
        raise ValueError("Valeur non finie dans le graphe")
    return repr(value) + "f"


def build_tables(graph, def_controls, points=()):
    # `points`: operations whose result is measured, as (lane, operation). They only read a bus.
    lanes = graph["lanes"]
    index = {lane["id"]: i for i, lane in enumerate(lanes)}
    order = [index[i] for i in graph["order"]]
    # The atelier exports logical host buses rather than physical ports.
    host = graph.get("host")
    host_lane = host_output = -1

    def external_modulation(op):
        definition = graph["defs"][op["def"]] if "def" in op else None
        faust = definition.get("faust") if isinstance(definition, dict) else None
        return isinstance(faust, dict) and any(m["source"] == "envelope" for m in faust.get("modulation", []))

    if host is not None:
        host_lane = index.get(host["input"]["lane"], -1)
        host_output = index.get(host["output"]["lane"], -1)
        if host_lane < 0 or host_output < 0:
            raise ValueError("Port hôte absent du circuit")
        entry, exit = lanes[host_lane], lanes[host_output]
        external = any(op["kind"] == "inputCompressor" or external_modulation(op)
                       for lane in lanes for op in lane["ops"])
        # Keep the historical one-lane host ABI, including its mono key.
        legacy = host_lane == host_output
        expected = {"input": {"lane": entry["id"], "width": entry["width"]},
                    "output": {"lane": exit["id"], "width": exit["width"]}}
        gated = not legacy and [op["kind"] for op in entry["ops"]] == ["sidechain"]
        if external or gated:
            expected["sidechain"] = {"lane": entry["id"], "width": 1 if legacy else 2}
        if (host != expected
                or (legacy and (len(lanes) != 1 or entry["width"] not in (1, 2) or entry["destinations"]))
                or (not legacy and (entry["width"] != 2 or exit["width"] != 2
                                    or (entry["ops"] and not gated) or exit["ops"] or exit["destinations"]))
                or any(lane["kind"] != ("source" if i == host_lane else "output" if i == host_output else "bus")
                       or lane.get("inputs") or lane.get("file") or lane.get("sidechain")
                       or any("physical" in d or d.get("lane") == entry["id"] for d in lane["destinations"])
                       or any(op["kind"] in ("input", "mix") for op in lane["ops"])
                       for i, lane in enumerate(lanes))):
            raise ValueError("Bus hôte incompatibles avec le circuit")
    values, ops, sends, maps, inputs, ports, controls, families, meters = [], [], [], [], [], [], [], [], []
    family_index = {}
    parameter_controls = {}
    links = []

    keys = []
    prefix = [""]

    # Key of a value, shared with MixerSurface.h (valueKey, sendKey): the interface binds its controls by key.
    def value(name, initial, key=None):
        values.append((name, float(initial)))
        keys.append(key or prefix[0] + name)
        return len(values) - 1

    logical_in = lanes[host_lane]["width"] if host_lane >= 0 else 0
    for i, lane in enumerate(lanes):
        if i == host_lane or lane["kind"] != "source":
            continue
        for first, width in runs(lane.get("inputs", [])):
            ports.append((i, width, first, True))
    port_base = {}
    logical_out = lanes[host_output]["width"] if host_output >= 0 else 0
    if host_lane >= 0 and "sidechain" in host:
        logical_in += host["sidechain"]["width"]
    for i, lane in enumerate(lanes):
        for d, dest in enumerate(lane["destinations"]):
            if "physical" in dest:
                ports.append((i, dest["width"], dest["physical"], False))
                port_base[(i, d)] = logical_out
                logical_out += dest["width"]
    lane_rows, measured = [], []
    point_of = {point: k for k, point in enumerate(points)}
    for i, lane in enumerate(lanes):
        width = lane["width"]
        first_input = -1 if i == host_lane else len(inputs)
        if i != host_lane and lane["kind"] == "source":
            # A file source starts with a zero bus; its Faust reader precedes Input.
            if lane.get("file") is not None:
                inputs.extend([-1] * width)
            elif len(lane.get("inputs", [])) != width:
                raise ValueError(f"« {lane['name']} » : {width} voies pour {len(lane.get('inputs', []))} entrées")
            else:
                inputs.extend(range(logical_in, logical_in + width))
                logical_in += width
        first_op = len(ops)
        # A read-only slot before the first consumer of a branch. Keep the original
        # operation numbers in control keys, even when adding or removing probes.
        entries = {at - 256 for owner, at in points if owner == i and at >= 256}

        def entry(bus):
            if bus in entries:
                entries.remove(bus)
                measured.append(point_of[i, 256 + bus])
                ops.append(dict(kind=OP_KINDS["Skip"], lane=i, deff=-1, bus=bus, a=-1, b=-1, aux=-1,
                                values=len(values), count=0, bypass=-1, key=-1, family=-1))

        entry(0)
        for op_index, op in enumerate(lane["ops"]):
            if op["kind"] != "lanePhase":
                entry(op["bus"])
            prefix[0] = f"{lane['id']}:{op_index}:"
            kind = op["kind"]
            args = dict(op.get("args", {}))
            row = dict(kind=0, lane=i, deff=-1, bus=op["bus"], a=-1, b=-1, aux=-1, values=len(values), count=0,
                       bypass=-1, key=-1, family=-1)
            if kind == "sidechain":
                if i != host_lane or not gated or op["bus"] != 0:
                    raise ValueError("Interrupteur hors entrée sidechain")
                row["kind"] = OP_KINDS["Sidechain"]
                row["bypass"] = value("@bypass", 1 if op.get("bypass") else 0)
            elif kind == "input":
                row["kind"] = OP_KINDS["Input"]
                row["a"] = value("mul", args.get("mul", 1))
                row["b"] = value("add", args.get("add", 0))
            elif kind == "laneTap":
                row["kind"] = OP_KINDS["Tap"]
                row["a"] = op["left"]
                if "pairIndex" in args:
                    value("pairIndex", args["pairIndex"])
                    value("pairGain", args.get("pairGain", 1))
            elif kind == "laneSum":
                row["kind"] = OP_KINDS["Sum"]
                row["a"], row["b"] = op["left"], op["right"]
                if op.get("family") == "wetDry":
                    value("wetPct", args["wetPct"])
                    row["bypass"] = value("@bypass", 1 if op.get("bypass") else 0)
                else:
                    value("leftGain", args.get("leftGain", 1))
                    value("rightGain", args.get("rightGain", 1))
            elif kind == "laneSelect":
                row["kind"] = OP_KINDS["Select"]
                row["a"] = op["left"]
                value("selectedB", args.get("selectedB", 0))
            elif kind == "laneMeter":
                row["kind"] = OP_KINDS["Meter"]
                row["a"] = len(meters)
                meters.append(op.get("meter", ""))
            else:
                if "def" not in op:
                    raise ValueError(f"Opération sans SynthDef : {kind}")
                row["deff"] = op["def"]
                row["kind"] = OP_KINDS["Split" if kind == "laneSplit" else "Mix" if kind == "mix" else "Dsp"]
                if kind == "laneSplit":
                    row["a"], row["b"] = op["low"], op["high"]
                if external_modulation(op):
                    if host_lane < 0:
                        raise ValueError("Modulation auxiliaire hors circuit hôte")
                    row["key"] = host_lane
                if kind == "inputCompressor":
                    if host_lane >= 0:
                        row["key"] = host_lane
                    elif lane.get("sidechain"):
                        row["key"] = index[lane["sidechain"]]
                    if row["key"] >= 0:
                        args["keyBus"] = 1
                if graph["defs"][op["def"]].get("faust",{}).get("id","").startswith("scmixer.file-source."):
                    value("@linkNudge",0)
                used = def_controls[op["def"]]
                # The host's SC-VST ABI is input data, never a model parameter.
                transport = set(used) & TRANSPORT_SPECS.keys()
                if TRANSPORT_SPECS.keys() & args.keys() or (transport and (
                        not graph["defs"][op["def"]].get("faust")
                        or transport != TRANSPORT_SPECS.keys())):
                    raise ValueError("Transport hôte incompatible avec le circuit")
                for name, initial in args.items():
                    value(name, initial)
                for name, default in used.items():
                    if name not in args and name not in transport:
                        value(name, default)
                if kind == "mix":
                    names = [n for n, _ in values[row["values"]:]]
                    for field, key in (("a", "volume"), ("b", "mute"), ("aux", "controlLag")):
                        if key not in names:
                            raise ValueError(f"Mix sans {key}")
                        row[field] = row["values"] + names.index(key)
                elif kind != "laneSplit":
                    row["bypass"] = value("@bypass", 1 if op.get("bypass") else 0)
            if op.get("family"):
                if op["family"] not in family_index:
                    family_index[op["family"]] = len(families)
                    families.append((op["family"], op.get("familyName", op["family"])))
                row["family"] = family_index[op["family"]]
                names = {values[k][0]: k for k in range(row["values"], len(values))}
                for control in op.get("controls", []):
                    if control["control"] in names:
                        if host is not None and op.get("id"):
                            parameter_controls[op["id"], control["control"]] = len(controls)
                        controls.append(dict(control, value=names[control["control"]], op=len(ops),
                                             family=row["family"]))
            for link in op.get("parameterLinks", []):
                links.append(((link["sourceStep"], link["sourceControl"]),
                              (op["id"], link["targetControl"]), link["depth"]))
            measured.append(point_of.get((i, op_index), -1))
            row["count"] = len(values) - row["values"]
            ops.append(row)
        if entries:
            raise ValueError("Entrée de bande introuvable")
        first_send = len(sends)
        for d, dest in enumerate(lane["destinations"]):
            gain = value("@send", 10 ** (dest.get("levelDb", 0) / 20), f"{lane['id']}:send{d}:gain")
            mute = value("@sendMute", 1 if dest.get("mute") else 0, f"{lane['id']}:send{d}:mute")
            if "physical" in dest:
                sends.append((-1, port_base[(i, d)], dest["width"], gain, mute, -1, 0))
                continue
            target = index.get(dest["lane"])
            if target is None:
                raise ValueError(f"« {lane['name']} » envoie vers un couloir absent : {dest['lane']}")
            cmap = dest.get("channelMap") or []
            first_map = len(maps) if cmap else -1
            for pair in cmap:
                if not (1 <= pair["from"] <= width and 1 <= pair["to"] <= lanes[target]["width"]):
                    raise ValueError(f"« {lane['name']} » : affectation de canaux hors du couloir")
                maps.append((pair["from"] - 1, pair["to"] - 1))
            if not cmap and (lane["kind"] != "source" or lanes[target]["kind"] != "output"):
                raise ValueError(f"« {lane['name']} » : envoi sans affectation de canaux")
            sends.append((target, -1, 2, gain, mute, first_map, len(cmap)))
        mute = -1 if i in (host_lane, host_output) else value("@mute", 1 if lane.get("mute") else 0, f"{lane['id']}:@mute")
        lane_rows.append((HOST_LANE_KIND if i == host_lane else HOST_OUTPUT_KIND if i == host_output else LANE_KINDS[lane["kind"]], width, lane["busCount"], first_op, len(ops) - first_op,
                          first_send, len(sends) - first_send, first_input, mute, lane["id"], lane["name"]))
    if len(set(keys)) != len(keys):
        raise ValueError("Clé de valeur répétée dans le graphe")
    # Stable step IDs are resolved only after collecting all controls. A source
    # can occur after its target, or in a different branch of the circuit.
    resolved = []
    for source, target, depth in links:
        if source not in parameter_controls or target not in parameter_controls:
            raise ValueError(f"Liaison sans contrôle exposé : {source} → {target}")
        resolved.append((parameter_controls[source], parameter_controls[target], depth))
    return dict(keys=keys, links=resolved, values=values, ops=ops, sends=sends, maps=maps, inputs=inputs, ports=ports, controls=controls,
                families=families, meters=meters, lanes=lane_rows, order=order, outputs=logical_out,
                inputCount=logical_in, points=len(point_of), measured=measured)


def array(kind, name, rows, empty, suffix=""):
    body = ",\n".join("    " + r for r in rows) if rows else "    " + empty
    return f"inline constexpr {kind} {name}[]{suffix} = {{\n{body}\n}};"


def write_graph_data(graph, def_controls, out, points=()):
    t = build_tables(graph, def_controls, points)
    lines = ["// Generated by graph_data.py from the exported graph. Do not edit.", "#pragma once",
             '#include "GraphTypes.h"', "namespace graph {"]
    for name, count in (("laneCount", len(t["lanes"])), ("opCount", len(t["ops"])), ("valueCount", len(t["values"])),
                        ("sendCount", len(t["sends"])), ("controlCount", len(t["controls"])),
                        ("familyCount", len(t["families"])), ("portCount", len(t["ports"])),
                        ("meterCount", len(t["meters"])), ("inputCount", t["inputCount"]),
                        ("outputCount", t["outputs"]), ("pointCount", t["points"])):
        lines.append(f"inline constexpr int {name} = {count};")
    lines.append(array("Lane", "lanes", ["{" + ",".join(map(str, r[:9])) + f",{c_string(r[9])},{c_string(r[10])}" + "}"
                                         for r in t["lanes"]], "{}"))
    lines.append(array("int", "order", [str(i) for i in t["order"]], "0"))
    lines.append(array("Op", "ops", ["{" + ",".join(str(r[k]) for k in ("kind", "lane", "deff", "bus", "a", "b", "aux",
                                                                         "values", "count", "bypass", "key", "family"))
                                     + "}" for r in t["ops"]], "{}"))
    linked = [str(d.get("faust", {}).get("id", "").startswith("scmixer.file-source.")).lower() for d in graph["defs"]]
    lines.append(array("bool", "linkDefinitions", linked, "false"))
    lines.append(array("int", "opPoint", [str(k) for k in t["measured"]], "-1"))
    lines.append(array("Send", "sends", ["{" + ",".join(map(str, r)) + "}" for r in t["sends"]], "{}"))
    lines.append(array("int", "channelMap", [f"{{{a},{b}}}" for a, b in t["maps"]], "{0,0}", "[2]"))
    lines.append(array("int", "inputChannels", [str(i) for i in t["inputs"]], "0"))
    lines.append(array("Value", "values", [f"{{{c_string(n)},{c_float(v)}}}" for n, v in t["values"]], '{"",0}'))
    lines.append(array("const char *", "transportControls", [c_string(n) for n in TRANSPORT_SPECS], '""'))
    lines.append(array("const char *", "valueKeys", [c_string(k) for k in t["keys"]], '""'))
    lines.append(array("Family", "families", [f"{{{c_string(i)},{c_string(n)}}}" for i, n in t["families"]],
                       "{nullptr,nullptr}"))
    rows = []
    for c in t["controls"]:
        boolean = c.get("type") == "boolean"
        lo = 0 if boolean else c.get("min", 0)
        hi = 1 if boolean else c.get("max", 1)
        rows.append(f"{{{c['value']},{c['op']},{c['family']},{c_string(c['label'])},{c_string(c.get('unit'))},"
                    f"{c_string(c.get('display'))},{c_float(lo if lo is not None else 0)},"
                    f"{c_float(hi if hi is not None else 1)},{str(boolean).lower()},{str(bool(c.get('log'))).lower()}}}")
    lines.append(array("Control", "controls", rows, "{}"))
    if t["links"]:
        lines.insert(2, '#include "faust/gui/ValueConverter.h"')
        lines.append("#define SCMIXER_PARAMETER_LINKS 1")
        lines.append("struct ParameterLink { int source, target; Interpolator offset; };")
        slots = ["-1"] * len(t["values"])
        rows = []
        for source, target, depth in t["links"]:
            slots[t["controls"][target]["value"]] = str(len(rows))
            rows.append(f"{{controls[{source}].value,{target},"
                        f"{{controls[{source}].min,controls[{source}].max,0,{c_float(depth)}}}}}")
        lines.append(array("int", "linkSlots", slots, "-1"))
        lines.append("inline const ParameterLink parameterLinks[] = {\n    " + ",\n    ".join(rows) + "\n};")
    lines.append(array("Port", "ports", [f"{{{l},{w},{f},{str(i).lower()}}}" for l, w, f, i in t["ports"]], "{}"))
    lines.append(array("const char *", "meterIds", [c_string(m) for m in t["meters"]], '""'))
    lines.append("} // namespace graph")
    lines.insert(2, "namespace graph { inline constexpr int fileCount=" +
                 str(sum(op["kind"]=="laneFile" for lane in graph["lanes"] for op in lane["ops"])) + "; }")
    lines.insert(2, "#define SCMIXER_LINK_FILES " + str(sum(graph["defs"][op["def"]].get("faust", {}).get("id", "").startswith("scmixer.file-source.") for lane in graph["lanes"] for op in lane["ops"] if "def" in op)))
    (out / "GraphData.h").write_text("\n".join(line for line in lines if line) + "\n", encoding="utf-8")
    return t
