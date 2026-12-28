"""Work the portable does not need to do, removed without changing the sound: the channels a band never carries, and the
functions a Faust loop computes at each sample to read them once per control block."""
import re

VARIANT_WIDTH = re.compile(r"_\d+$")
# Words of a formula that treats each channel alone. Any other one (size, asArray, Splay, a stereo reverb…) may read the
# number of channels or mix them: its step keeps the width of the lane.
CHANNEL_UGENS = {"BLowPass", "BHiPass", "BPeakEQ", "BLowShelf", "BHiShelf", "BAllPass", "BBandPass", "BBandStop", "BPF", "BRF",
                 "LPF", "HPF", "RLPF", "RHPF", "Resonz", "MoogFF", "LeakDC", "Clip", "Lag", "LagUD", "VarLag"}
CHANNEL_WORDS = {"input", "dry", "ar", "kr", "dbamp", "ampdb", "log", "exp", "pow", "sqrt", "squared", "reciprocal", "abs", "sign",
                 "min", "max", "clip", "linexp", "linlin", "tanh", "softclip", "distort"}
CHANNEL_DEFS = re.compile(r"mx_(inputGain|eq|[hl]p[A-Z]\w*)_\d+")


def by_channel(definition):
    """Whether the first two channels come out the same, however many follow them."""
    variant = definition.get("variant")
    if not variant:
        return bool(CHANNEL_DEFS.fullmatch(definition["name"]))
    formula = variant.get("formula")
    words = CHANNEL_UGENS | CHANNEL_WORDS | {control["name"] for control in variant.get("controls", [])}
    return (type(formula) is str and not set(formula) & set("[]{}|\\\"'!;=")
            and set(re.findall(r"[A-Za-z_]\w*", re.sub(r"\b\d+(\.\d+)?(e[+-]?\d+)?\b", "", formula))) <= words)


def narrow(graph):
    """Steps of the bands of a splitter in pairs, on two channels instead of the whole width of their lane. Only bands
    whose sum is then read by its first pair alone: nothing of the other channels can be heard. A band with
    a step that is not known to treat each channel alone keeps the width of its lane."""
    defs, known = graph["defs"], {}

    def stereo(index):
        if index not in known:
            known[index] = len(defs)
            defs.append(defs[index] | dict(name=VARIANT_WIDTH.sub("_2", defs[index]["name"]), width=2))
        return known[index]

    narrowed = 0
    for lane in graph["lanes"]:
        ops = lane["ops"]
        if lane["width"] <= 2:
            continue
        for bus in {op["left"] for op in ops if op["kind"] == "laneTap" and op["bus"] != op["left"]}:
            touching = [i for i, op in enumerate(ops) if op["bus"] == bus or bus in (op.get("left"), op.get("right"),
                                                                                    op.get("low"), op.get("high"))]
            first, last = ops[touching[0]], ops[touching[-1]]
            steps = [ops[i] for i in touching[1:-1]]
            # Filled once by a pair, read once by a sum, and nothing but steps of the band in between.
            if (first["kind"] != "laneTap" or first["left"] != bus or first.get("args", {}).get("pairIndex", 0) == 0
                    or last["kind"] != "laneSum" or last["bus"] == bus
                    or any(op["bus"] != bus or ("def" not in op and op["kind"] != "laneMeter") for op in steps)
                    or any(op["kind"] in ("laneSplit", "mix", "inputCompressor") for op in steps)
                    # One step that reads the other channels hears what every step before it leaves there.
                    or not all(by_channel(defs[op["def"]]) for op in steps if "def" in op)):
                continue
            # The sum of the bands goes through a tap of its first pair before any other step reads it.
            after = next((op for op in ops[touching[-1] + 1:] if op["kind"] != "laneSum" and last["bus"] in (op["bus"], op.get("left"))),
                         None)
            if (not after or after["kind"] != "laneTap" or after["left"] != after["bus"]
                    or after.get("args", {}).get("pairIndex", 0) < 1):
                continue
            for op in steps:
                if "def" in op and defs[op["def"]]["width"] > 2:
                    op["def"] = stereo(op["def"])
                    narrowed += 1
    if narrowed:
        # The definitions no step uses any more would be compiled for nothing.
        used = {op["def"] for lane in graph["lanes"] for op in lane["ops"] if "def" in op}
        # File decoding uses the canonical preparation DSP through its factory,
        # not op.def. Preserve that required dependency when pruning bands.
        if any(defs[i]["name"].startswith(("scmixer.file-player.", "scmixer.file-source.")) for i in used):
            used.update(i for i,d in enumerate(defs) if d["name"]=="scmixer.file-preparation")
        used = sorted(used)
        graph["defs"] = [defs[i] for i in used]
        for lane in graph["lanes"]:
            for op in lane["ops"]:
                if "def" in op:
                    op["def"] = used.index(op["def"])
        print(f"{narrowed} band steps on two channels", flush=True)
    return graph


ASSIGN = re.compile(r"^(\s*)float (f\w+) = (.*std::(?:pow|exp|log|log10|sin|cos|tan|sqrt|sinh|cosh)\(.*);$")


def once_per_block(code):
    """-sts computes both arms of a select. A costly arm that only the first sample of a control block keeps is computed
    for that sample alone: float f = E; ... (iFirst) ? f : previous  ->  float f = (iFirst) ? E : 0."""
    head, mark, loop = code.partition("for (int i0 = 0; i0 < count;")
    if not mark:
        return code
    lines = loop.split("\n")
    count = 0
    for i, line in enumerate(lines):
        found = ASSIGN.match(line)
        if not found:
            continue
        indent, name, value = found.groups()
        uses = [j for j, other in enumerate(lines) if j != i and re.search(rf"\b{name}\b", other)]
        if len(uses) != 1 or uses[0] < i or len(re.findall(rf"\b{name}\b", lines[uses[0]])) != 1:
            continue
        select = re.search(rf"\(\((iTemp\d+)\) \? {name} : ", lines[uses[0]])
        if not select:
            continue
        # The flag is known before the value, and is the start of a control block.
        flag = select[1]
        known = next((other for other in lines[:i] if re.match(rf"\s*int {flag} = ", other)), "")
        if not re.search(r"= iTemp\d+ == 0;$", known):
            continue
        lines[i] = f"{indent}float {name} = (({flag}) ? {value} : 0.0f);"
        count += 1
    if count:
        print(f"{count} functions computed once per control block", flush=True)
    return head + mark + "\n".join(lines)
