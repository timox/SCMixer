"""Recognize only a closed chain of eight stereo, two-section parametric bands."""
import re

SOS = r"\(w_in, w_a0, w_a1, w_a2, w_b1, w_b2).(sc.sos_k(w_in, w_a0, w_a1, w_a2, w_b1, w_b2))"
SUB = r"\(w_a, w_b).((w_a - w_b))"
MIX = r"\(w_in, w_mul, w_add).(sc.fadd(sc.fmul(w_in, w_mul), w_add))"
SELECT = r"\(w_which).(sc.select(2, w_which, ({}, in{})))"


def extract(audio, control, count):
    # Walk back from both outputs. Reject mismatched L/R coefficients, missing
    # ramps or any other wiring. Unknown graphs retain the scalar translation.
    decl = re.search(r"process\(in0, in1\) = (u\d+), (u\d+)\n", audio)
    if not decl:
        return None
    lines = dict(re.findall(r"^    (u\d+) = (.*);$", audio, re.M))
    reads = dict(re.findall(r"(u\d+) = mxRead\((\d+), ba.time\)", audio))

    def inputs(key, operation):
        args, _, op = lines[key].partition(" : ")
        if op != operation or not args.startswith("(") or not args.endswith(")"):
            raise ValueError
        return args[1:-1].split(", ")

    def walk(key, channel):
        last = re.search(r"\(u(\d+), in[01]\)", lines[key])
        if not last:
            raise ValueError
        signal = "u" + last[1]
        if inputs(key, SELECT.format(signal, channel)) != ["ctl_eqBypass"]:
            raise ValueError
        indices = []
        for _ in range(8):
            delta, gain, dry = inputs(signal, MIX)
            wet, ref = inputs(delta, SUB)
            stage, *b = inputs(wet, SOS)
            src, *a = inputs(stage, SOS)
            ramp = re.fullmatch(r"sc.kr2ar\((u\d+)\)", gain)
            if dry != src or ref != src or not ramp or len(a) != 5 or len(b) != 5:
                raise ValueError
            indices.append([reads[x] for x in a + b + [ramp[1]]])
            signal = dry
        return signal, indices[::-1]

    try:
        left, indices = walk(decl[1], 0)
        right, other = walk(decl[2], 1)
    except (ValueError, KeyError):
        return None
    if indices != other or left == right or audio.count("sc.sos_k(") != 32:
        return None
    # Preserve the stereo prefix. The validated suffix is evaluated in C++.
    start = re.search(r"^    u\d+ = .*sc\.sos_k\(", audio, re.M)
    if not start or control.count("\nwith {") != 1:
        return None
    audio = audio[:start.start()] + "};\n"
    if any(f"    {k} = " not in audio for k in (left, right)):
        return None
    audio = audio.replace(decl[0], f"process(in0, in1) = {left}, {right}\n")
    control = control.replace("\nwith {", ", ctl_eqBypass\nwith {", 1)
    return audio, control, count + 1, indices


def bind(code, count, indices):
    signature = "virtual void compute(int count, FAUSTFLOAT** RESTRICT inputs, FAUSTFLOAT** RESTRICT outputs) {"
    ctrl, sep, code = code.partition("#undef FAUSTCLASS\n")
    if not sep or code.count(signature) != 1 or code.count("mxPos = 0; mxControls.instanceClear();") != 1:
        return None
    # Unlike the smoothed parameters, Select reads the bypass slider on every
    # compute call, even when a device callback cuts through a control block.
    slider = re.findall(r'addHorizontalSlider\("eqBypass", &(fHslider\d+),', ctrl)
    if len(slider) != 1 or ctrl.count(signature) != 1:
        return None
    ctrl = ctrl.replace(signature, "bool mxBypass() const { return " + slider[0] + " >= 1; }\n" + signature)
    table = ",\n".join("{" + ", ".join(row) + "}" for row in indices)
    wrapper = f"""
    mxoutput::Equalizer mxEq;
    {signature}
        static constexpr int bands[8][11] = {{ {table} }};
        for (int offset = 0; offset < count;) {{
            const int pos = int(mxPos);
            const int n = std::min(count - offset, 64 - pos);
            float *src[] = {{inputs[0]+offset, inputs[1]+offset}};
            float *dst[] = {{outputs[0]+offset, outputs[1]+offset}};
            mxPrefix(n, src, dst);
            mxEq.process(inputs, outputs, offset, n, pos, mxValues, bands, mxControls.mxBypass());
            offset += n;
        }}
    }}
    void mxPrefix(int count, FAUSTFLOAT** RESTRICT inputs, FAUSTFLOAT** RESTRICT outputs) {{
"""
    code = code.replace("mxPos = 0; mxControls.instanceClear();", "mxEq = {}; mxPos = 0; mxControls.instanceClear();")
    return '#include "StereoEq.h"\n' + ctrl + sep + code.replace(signature, wrapper)
