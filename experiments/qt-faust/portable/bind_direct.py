"""Bind only the SC-VST direct host ABI to FaustCollision's input/control ABI."""
from dataclasses import replace
from pathlib import Path

TRANSPORT_SPECS = {
    "hostBpm": dict(min=0, max=1000, default=0, warp="lin"),
    "hostPhase": dict(min=0, max=1, default=0, warp="lin"),
    "hostPositioned": dict(min=0, max=1, default=0, warp="lin"),
}



def bind_direct(definition, scsyndef, macro_specs, *, with_transport=True):
    """Translate bus reads, not effects; reject unfamiliar graph topology."""
    transport = TRANSPORT_SPECS if with_transport else {}
    Const, Ref, UGen = scsyndef.Const, scsyndef.Ref, scsyndef.UGen
    if definition.params or definition.param_names or definition.variants:
        raise ValueError("Unexpected controls in SC-VST direct SynthDef")
    if len(macro_specs) != 16 or set(macro_specs) & set(TRANSPORT_SPECS):
        raise ValueError("Expected sixteen distinct physical macro slots")
    expected = {("ar", 2): 2, ("kr", 0): 16}
    if with_transport:
        expected[("kr", 16)] = len(transport)
    seen = set()
    ugens = [UGen(0, "NumOutputBuses", "ir", 0, [], ["ir"])]
    params, param_names = [], {}
    for u in definition.ugens:
        index = u.index + 1
        inputs = [Ref(i.ugen + 1, i.output) if isinstance(i, Ref) else i for i in u.inputs]
        if u.cls == "In":
            if len(inputs) != 1 or not isinstance(inputs[0], Const):
                raise ValueError("Computed bus is not part of the direct host ABI")
            key = (u.rate, inputs[0].value)
            if key not in expected or key in seen or u.output_rates != [u.rate] * expected[key]:
                raise ValueError(f"Unexpected direct host bus: {key}")
            seen.add(key)
            if key == ("ar", 2):
                ugens.append(replace(u, index=index, inputs=[Ref(0, 0)]))
            else:
                specs = macro_specs if key == ("kr", 0) else transport
                start = len(params)
                for name, spec in specs.items():
                    param_names[len(params)] = name
                    params.append(spec["default"])
                ugens.append(UGen(index, "Control", "kr", start, [], u.output_rates))
        else:
            ugens.append(replace(u, index=index, inputs=inputs))
    if seen != set(expected):
        raise ValueError(f"Missing direct host buses: {set(expected) - seen}")
    return replace(definition, ugens=ugens, params=params, param_names=param_names), {
        "specs": {**macro_specs, **transport}
    }


def direct_table(table):
    """Override only the block-rate ramp. Retain the upstream taps and feedback."""
    for kind in "CLN":
        table["Delay" + kind]["faust"]["ar"] = "mxDelay" + kind.lower() + "({in}, {maxdelaytime}, {delaytime})"
    table["AllpassC"]["faust"]["ar"] = "mxDiffuse({in}, {maxdelaytime}, {delaytime}, {decaytime})"
    return table


def direct_program(code, name):
    if name == "Direct - Repliement":
        # The multiply and fold operators interpolate differently in BinaryOpUGens.
        for key, level in (("drive", "mxProductLevel"), ("seuil", "mxFoldLevel")):
            before = f"sc.kr2ar(ctl_{key})"
            if code.count(before) != 2:
                raise ValueError(f"{name}: unexpected stereo ramp for {key}")
            code = code.replace(before, f"{level}(ctl_{key})")
        return code + Path(__file__).with_name("direct_ramps.lib").read_text(encoding="utf-8")

    wrappers = [f"mxDelay{k}(x,m,t) = sc.delay{k}_d(x,mxDelaySamples(t,m),m);"
                for k in "cln" if f"mxDelay{k}(" in code]
    if "mxDiffuse(" in code:
        wrappers.append("mxDiffuse(x,m,t,d) = sc.allpassx(3,x,mxDelaySamples(t,m),sc.calcfb_k(t,d),m);")
    if not wrappers:
        return code
    return code + Path(__file__).with_name("direct_delay.lib").read_text(encoding="utf-8") + "\n".join(wrappers) + "\n"


def rounded_controls(code, name):
    """Double state with float UGen outputs on the control bus and delay ramp."""
    if "sc.a2k(" not in code:
        return code
    program = (code.replace("sc.a2k(", "mxControl(")
            .replace("previous + delta, target", "mxRound(previous + delta), target")
            .replace("target = sc.dsampc(timeK, maximum);", "target = mxRound(sc.dsampc(timeK, maximum));")
            + """
mxFma = ffunction(float fmaf(float, float, float), <math.h>, "");
mxRound(x) = mxFma(x,1.0,0.0);
mxControl(x) = sc.a2k(mxRound(x));
""")

    # Impulse_next_ki stores the sample duration and frequency product as floats.
    if "sc.impulse(w_freq, 0.0)" in program:
        program = program.replace("sc.impulse(w_freq, 0.0)", "mxImpulse(w_freq)")
        program += Path(__file__).with_name("direct_impulse.lib").read_text(encoding="utf-8")
    return constructor_input(program, name)


def constructor_input(program, name):
    """LeakDC's x[-1] is the upstream constructor sample, before its first audio tick."""
    if name not in ("Acid - 12 Gorge", "Acid - 15 Orbite"):
        return program
    import re
    # Follow the generated wires. Do not assign meaning to UGen numbers.
    nodes = dict(re.findall(r"^    (u\d+) = (.*);$", program, re.M))
    extra = """
mxLeak(x,b,initial) = (tick ~ _) : !,_
with {
    tick(prev) = select2(sc.blockend,y,sc.zap(y)),y
    with {
        y = x - select2(ba.time == 0,x',initial) + b*prev;
    };
};
"""
    if name.endswith("Gorge"):
        extra += """
mxBpfStart(x,f,bw) = x * (sc.bpfc(f,bw) : _,!,!);
"""
    else:
        coeffs = set(re.findall(r"sc\.freqshift_kk\((\([^)]*\))", program))
        if len(coeffs) != 1:
            raise ValueError("Expected one shared Hilbert coefficient set")
        extra += "\nmxShiftStart(x) = par(i,24,float(ba.time<0)) : sc.fs_step(" + coeffs.pop() + ",x) : _,par(i,25,!);\n"

    def arguments(key, operation):
        expression = nodes[key]
        if operation not in expression:
            raise ValueError("Unexpected constructor path for " + name)
        return expression[1:expression.index(") : ")].split(", ")

    def seed(match):
        input_key = match[1]
        if name.endswith("Gorge"):
            summed, = arguments(input_key, "w_a * 4.0")
            left, right = arguments(summed, "w_a + w_b")
            taps = ["mxBpfStart(" + ",".join(arguments(k, "sc.bpf(")) + ")" for k in (left, right)]
            initial = "4.0*(" + "+".join(taps) + ")"
        else:
            shifted, drive = arguments(input_key, "w_a * w_b")
            drive = drive.removeprefix("sc.kr2ar(").removesuffix(")")
            x, _ = arguments(shifted, "sc.freqshift_kk(")
            initial = f"mxShiftStart({x})*{drive}"
        return match[0].replace("sc.leakdc", "mxLeak")[:-1] + ", " + initial + ")"

    program, count = re.subn(r"\((u\d+)\) : \\\(w_in\)\.\(sc\.leakdc\(w_in, [^)]+\)", seed, program)
    if count != 2:
        raise ValueError("Expected stereo LeakDC after stateful processors")
    return program + extra
