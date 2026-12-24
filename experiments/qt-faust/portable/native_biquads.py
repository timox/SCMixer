"""Lower control-rate BEQ and SOS nodes of the pinned FaustCollision translator.

The generated scalar Faust calls carry ba.time to keep the original 64-sample
clock even in partial callbacks. -sts forces both arms of selects to run.
If the compiler does not emit a single unconditional call per node, retain
the original translation for that SynthDef.
"""
import re
import channel_pairs

KINDS = dict(blpc="Low", bhpc="High", ballc="AllPass", bpkc="Peak", blshc="LowShelf", bhshc="HighShelf")
# Signal inputs are generally bound by a Faust lambda. Its arguments in the
# pinned translator are wires or numeric literals, never nested expressions.
NODE = re.compile(r"sc\.(?:beq_k\(sc\.(\w+), |sos_k\()([^();]+)\)")


def lower(source):
    sections = {}
    declarations = []

    def node(match):
        coefficient, args = match.groups()
        if coefficient and coefficient not in KINDS:
            return match[0]
        name = f"mxNativeBQ{len(sections)}"
        sections[name] = KINDS[coefficient] if coefficient else "Sos"
        types = "float, " * (4 if coefficient else 6) + "int"
        declarations.append(f'{name} = ffunction(float {name}({types}), <math.h>, "");')
        return f"{name}({args}, ba.time)"

    code = NODE.sub(node, source)
    return "\n".join(declarations + [code]), sections


def bind(code, name, sections, *, vectorize=True):
    marker = f"class {name} : public dsp {{"
    reset = "virtual void instanceClear() {"
    loop = code.partition("for (int i0 = 0; i0 < count;")[2]
    if code.count(marker) != 1 or code.count(reset) != 1 or not loop:
        return None
    members, resets = [], []
    for field, kind in sections.items():
        token = field + "("
        if code.count(token) != 1 or token not in loop or "?" in loop.split(token)[0].splitlines()[-1]:
            return None
    paired = {}
    if vectorize:
        code, paired = channel_pairs.pair(code, sections)
    for field, kind in sections.items():
        if field in paired.values():
            continue
        state = ", mxbiquad::Stereo" if field in paired else ""
        members.append(f"    mxbiquad::Section<mxbiquad::Kind::{kind}{state}> {field};")
        resets.append(f"        {field} = {{}};")
    code = code.replace(marker, "\n".join([marker, *members]))
    return '#include "NativeBiquad.h"\n' + code.replace(reset, "\n".join([reset, *resets]))


def share_eq_branches(source):
    """Share identical filter chains feeding the DJ EQ treble kill and shelf.

    Only alias deterministic expressions with identical inputs inside a
    single straight-line SynthDef. Different channels still own separate
    filter histories. Keep names so references in the process result work.
    """
    if "sc.beq_k(sc.blshc," not in source or "sc.beq_k(sc.bhshc," not in source:
        return source
    if source.count("with {") != 1 or source.count("process(") != 1:
        return source
    aliases, seen = {}, {}
    allowed = {"a2k", "uclip_std", "hpf", "lpf", "beq_k", "blshc", "bhshc",
               "bpkc", "kr2ar", "fadd", "fmul"}

    def simplify(match):
        key, expr = match.groups()
        calls = set(re.findall(r"sc\.(\w+)", expr))
        if not calls or not calls <= allowed:
            return match[0]
        if re.search(r"(?!max\()(?<![.\w])\w+\(", expr) or "~" in expr:
            return match[0]
        normalized = re.sub(r"\bu\d+\b", lambda m: aliases.get(m[0], m[0]), expr)
        original = seen.setdefault(normalized, key)
        aliases[key] = original
        return match[0] if original == key else f"    {key} = {original};"

    return re.sub(r"^    (u\d+) = (.+);$", simplify, source, flags=re.M)
