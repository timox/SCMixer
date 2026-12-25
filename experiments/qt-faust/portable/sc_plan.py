"""Graph of a portable model as sclang data (scengine/player.scd), from the tables of GraphData.h: both executors share
the indices of the values, of the probes and of the channels."""
import shutil

from graph_data import build_tables, OP_KINDS, LANE_KINDS

NAMES = {OP_KINDS[k]: v for k, v in dict(Input="input", Dsp="dsp", Split="split", Mix="mix", Tap="tap", Sum="sum",
                                        Select="select", Meter="meter", Skip="skip").items()}
LANES = {LANE_KINDS[k]: k for k in LANE_KINDS}


def number(value):
    return repr(round(float(value), 9)) if isinstance(value, float) else str(int(value))


def literal(value):
    """Nested literal array of sclang: numbers, symbols and nil."""
    if value is None:
        return "nil"
    if isinstance(value, str):
        return "'" + value.replace("\\", "").replace("'", "") + "'"
    if isinstance(value, (list, tuple)):
        return "[" + ",".join(literal(v) for v in value) + "]"
    return number(value)


def write_plan(graph, def_controls, path, points=()):
    """`def_controls`: controls of every SynthDef with their default. An operation names its SynthDef by its index in the
    model (defs/s<index>.scsyndef), or by its name for the taps, sums and selections of the lanes."""
    t = build_tables(graph, def_controls, points)
    # Arguments fixed when the SynthDef is built for the compiled console: given at the creation of the node here.
    fixed = {i: [x for pair in d.get("fixed", {}).items() for x in (pair[0], float(pair[1]))]
             for i, d in enumerate(graph["defs"])}
    lanes = []
    def logical(first):
        """First logical input of a lane, -1 for an audio file."""
        return t["inputs"][first] if first < len(t["inputs"]) else -1

    for kind, width, buses, first_op, op_count, first_send, send_count, first_input, mute, _, _ in t["lanes"]:
        ops = []
        for i in range(first_op, first_op + op_count):
            op = t["ops"][i]
            name = NAMES[op["kind"]]
            definition = op["deff"]
            if name in ("tap", "sum", "select"):
                definition = f"mx_lane{name.capitalize()}_{width}"
            ops.append([name, definition, op["bus"], op["a"], op["b"], op["aux"], op["values"], op["count"], op["bypass"],
                        op["key"], t["measured"][i], fixed.get(op["deff"], [])])
        sends = []
        for lane, physical, send_width, gain, muted, first_map, map_count in t["sends"][first_send:first_send + send_count]:
            pairs = [list(pair) for pair in t["maps"][first_map:first_map + map_count]] if first_map >= 0 else None
            sends.append([lane, physical, send_width, gain, muted, pairs])
        lanes.append([LANES[kind], width, buses, mute, logical(first_input), ops, sends])
    text = ("// Généré par sc_plan.py. Ne pas modifier.\n(\n"
            f"values: #{literal([float(v) for _, v in t['values']])},\n"
            f"controls: #{literal([name for name, _ in t['values']])},\n"
            f"order: #{literal(t['order'])},\n"
            f"lanes: #{literal(lanes)}\n)\n")
    path.write_text(text, encoding="utf-8")
    return t


def embed(source, target):
    """Copy of SuperCollider for a portable: language, server, class library and plugins, without its editor, its help nor
    the server that a portable does not start."""
    shutil.copytree(source, target, ignore=shutil.ignore_patterns(
        "scide*", "supernova*", "*_supernova.scx", "HelpSource", "examples", "sounds", "translations", "Uninstall*"))
    missing = [name for name in ("sclang.exe", "scsynth.exe", "SCClassLibrary", "plugins") if not (target / name).exists()]
    if missing:
        raise RuntimeError(f"SuperCollider incomplet : {missing}")
    licence = next((p for p in sorted(source.glob("COPYING*"))), None)
    if licence:
        shutil.copy2(licence, target / "SuperCollider-GPL-3.txt")
