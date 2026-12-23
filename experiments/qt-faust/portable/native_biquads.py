"""Lower control-rate BEQ and SOS nodes of the pinned FaustCollision translator.

The generated scalar Faust calls carry ba.time to keep the original 64-sample
clock even in partial callbacks. -sts forces both arms of selects to run.
If the compiler does not emit a single unconditional call per node, retain
the original translation for that SynthDef.
"""
import re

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


def bind(code, name, sections):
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
        members.append(f"    mxbiquad::Section<mxbiquad::Kind::{kind}> {field};")
        resets.append(f"        {field} = {{}};")
    code = code.replace(marker, "\n".join([marker, *members]))
    return '#include "NativeBiquad.h"\n' + code.replace(reset, "\n".join([reset, *resets]))
