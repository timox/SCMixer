"""Work the portable does not need to do, removed without changing the sound: the channels a band never carries, and the
functions a Faust loop computes at each sample to read them once per control block."""
import re

# Reads channels of a lane into the bus of a band: with a pair (or a sum by side), only the first two carry a signal.
VARIANT_WIDTH = re.compile(r"_\d+$")


def narrow(graph):
    """Steps of the bands of a splitter in pairs, on two channels instead of the whole width of their lane. Only bands
    whose sum is then read by its first pair alone: nothing of the other channels can be heard, whatever the step."""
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
                    or any(op["kind"] in ("laneSplit", "mix", "inputCompressor") for op in steps)):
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
        used = sorted({op["def"] for lane in graph["lanes"] for op in lane["ops"] if "def" in op})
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
