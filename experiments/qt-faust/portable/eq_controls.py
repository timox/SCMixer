"""Separate the portable output EQ's control-only graph from its audio loop.

The pinned translator expresses every kr node as sc.a2k(...). Running that
entire subgraph at 750 Hz avoids evaluating all eight bands 48,000 times/s.
Only accept a closed graph of known scalar operations and Lag.kr.
"""
import re

# Same recurrence as sc.rec1_kr(lagstep,...), with one tick per block.
LAG = r"""
mxLag(x,t) = (\(fy).(nv,nv with {
    y1 = select2(ba.time == 0, fy, x);
    nv = sc.zap(sc.lagstep(x, y1, sc.dec60k(t)));
})) ~ _ : !, _;
"""


def split(source):
    if "ctl_eqBand1Enabled =" not in source or "sc.sos_k(" not in source:
        return None
    prefix, sep, body = source.partition("process(")
    if not sep or "with {" not in body:
        return None
    audio, control = [], {}
    for line in body.splitlines():
        m = re.fullmatch(r"    (u\d+) = sc\.a2k\((.*)\);", line)
        if not m:
            # Scalar SampleRate, SampleDur and constant products.
            m = re.fullmatch(r"    (u\d+) = ([0-9.e+-]+|\(u\d+\) : .*?\(\(w_a \* [0-9.e+-]+\)\));", line)
        if m:
            control[m[1]] = m[2]
        else:
            audio.append(line)
    audio = sep + "\n".join(audio)
    values = "\n".join(control.values())
    if not control or re.search(r"\bin\d+\b", values):
        return None
    if set(re.findall(r"\bu\d+\b", values)) - control.keys():
        return None
    if set(re.findall(r"sc\.(\w+)", values)) - {"lag_kr", "recip", "select", "ssqrt", "spow", "fadd", "fmul"}:
        return None
    sliders = lambda s: set(re.findall(r"\bctl_\w+", s))
    if sliders(audio) & sliders(values):
        return None
    used = set(re.findall(r"\bu\d+\b", audio))
    outputs = [key for key in control if key in used]
    if not outputs:
        return None
    equations = "\n".join(f"    {k} = {v};" for k, v in control.items())
    ctrl = prefix + LAG + "process = " + ", ".join(outputs) + "\nwith {\n"
    ctrl += equations.replace("sc.lag_kr(", "mxLag(") + "\n};\n"
    reads = "\n".join(f"    {key} = mxRead({i}, ba.time);" for i, key in enumerate(outputs))
    audio = prefix + 'mxRead = ffunction(float mxRead(int, int), <math.h>, "");\n' + audio.replace("with {", "with {\n" + reads, 1)
    return audio, ctrl, len(outputs)


def bind(code, name, ctrl, count):
    # All storage belongs to this DSP. Keep the 64-frame clock across short calls.
    hooks = {
        f"class {name} : public dsp {{": f"""
    {name}Controls mxControls;
    float mxValues[{count}]{{}};
    unsigned mxPos = 0;
    float mxRead(int index, int) const {{ return mxValues[index]; }}
    void mxTick() {{
        if (!mxPos) {{
            float *out[{count}];
            for (int j = 0; j < {count}; ++j) out[j] = &mxValues[j];
            mxControls.compute(1, nullptr, out);
        }}
        mxPos = (mxPos + 1) & 63;
    }}""",
        "virtual void instanceConstants(int sample_rate) {": "mxControls.instanceConstants(sample_rate);",
        "virtual void instanceResetUserInterface() {": "mxControls.instanceResetUserInterface();",
        "virtual void instanceClear() {": "mxPos = 0; mxControls.instanceClear();",
        "virtual void buildUserInterface(UI* ui_interface) {": "mxControls.buildUserInterface(ui_interface);",
    }
    for key, statement in hooks.items():
        if code.count(key) != 1:
            return None
        code = code.replace(key, key + "\n" + statement)
    # Faust 2.79 emits a plain integer increment; 2.95 uses its wrapping helper.
    loop = r"for \(int i0 = 0; i0 < count; i0 = (?:faust_wrap_add\(i0, 1\)|i0 \+ 1)\) \{"
    code, loops = re.subn(loop, lambda m: m[0] + "\nmxTick();", code)
    if loops != 1:
        return None
    return ctrl + "\n#undef FAUSTCLASS\n" + code
