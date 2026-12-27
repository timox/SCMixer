"""Regression checks independent of the exported model."""
import json
import subprocess
import tempfile
from pathlib import Path
from unittest import TestCase
from unittest.mock import patch

import portable_defs
from compile_options import new_record, record_generated, run_native, sha256, write_record
from version import verify_compile_options

from native_biquads import bind, lower

source = r"""
u1 = (x) : \(w_in).(sc.beq_k(sc.blpc, w_in, freq, rq, 0.0));
u2 = sc.sos_k(u1, a0, a1, a2, b1, b2);
u3 = sc.beq_k(sc.unknown, u2, freq, rq, 0.0);
u4 = sc.sos_a(u3, a0, a1, a2, b1, b2);
"""
code, sections = lower(source)
assert sections == {"mxNativeBQ0": "Low", "mxNativeBQ1": "Sos"}
assert "sc.unknown" in code and "sc.sos_a" in code and code.count("ba.time") == 2
header = """class d0 : public dsp {
virtual void instanceClear() {}
void compute(int count) {
for (int i0 = 0; i0 < count; i0++) {
    float x = mxNativeBQ0(input, f, q, db, i0);
    output = mxNativeBQ1(x, a, b, c, d, e, i0);
}
}
};"""
assert bind(header, "d0", sections).count(" = {};") == 2
assert not bind(header.replace("output = ", "output = bypass ? 0 : "), "d0", sections)
assert not bind(header.replace("mxNativeBQ1", "mxNativeBQ0"), "d0", sections)
assert not bind(header.replace("instanceClear", "clear"), "d0", sections)

with tempfile.TemporaryDirectory() as tmp:
    exe = Path(tmp) / "sections.exe"
    src = Path(__file__).resolve().parent
    subprocess.run(["g++", "-std=c++17", "-O3", "-ffp-contract=off",
                    src / "test_native_biquads.cpp", "-o", exe], check=True)
    subprocess.run([exe], check=True)

import eq_controls

eq = """ctl_eqBand1Enabled = hslider("eqBand1Enabled",0,0,1,1);
process(in0) = u2
with {
    u1 = sc.a2k(ctl_eqBand1Enabled);
    u2 = sc.sos_k(in0, u1, 0, 0, 0, 0);
};
"""
audio, ctrl, count = eq_controls.split(eq)
assert count == 1 and "mxRead(0, ba.time)" in audio and "process = u1" in ctrl
assert not eq_controls.split(eq.replace("sc.a2k(ctl_eqBand1Enabled)", "sc.a2k(in0)"))
assert not eq_controls.split(eq.replace("sc.a2k(ctl_eqBand1Enabled)", "sc.a2k(sc.unknown(0))"))

# Both installed/compiler-pinned forms describe exactly the same loop;
# any other or ambiguous loop must be refused by the integration step.
eq_header = """class d0 : public dsp {
virtual void instanceConstants(int sample_rate) {}
virtual void instanceResetUserInterface() {}
virtual void instanceClear() {}
virtual void buildUserInterface(UI* ui_interface) {}
void compute(int count) {
for (int i0 = 0; i0 < count; i0 = INCREMENT) {}
}
};"""
for increment in ("i0 + 1", "faust_wrap_add(i0, 1)"):
    bound = eq_controls.bind(eq_header.replace("INCREMENT", increment), "d0", "controls", 1)
    assert bound.count("mxTick();") == 1
assert not eq_controls.bind(eq_header.replace("INCREMENT", "i0 + 2"), "d0", "controls", 1)

from native_biquads import share_eq_branches

chain = r"""
process(in0,in1) = u3, u4
with {
    u1 = sc.a2k(gain);
    u2 = sc.a2k(gain);
    u3 = sc.beq_k(sc.blshc, in0, 250, 1, u1);
    u4 = sc.beq_k(sc.blshc, in1, 250, 1, u2);
    u5 = sc.beq_k(sc.blshc, in0, 250, 1, u2);
    u6 = sc.beq_k(sc.bhshc, in0, 250, 1, u1);
    u7 = sc.a2k(sc.noise(0));
    u8 = sc.a2k(sc.noise(0));
};
"""
shared = share_eq_branches(chain)
assert "u5 = u3;" in shared and "u2 = u1;" in shared
assert "u4 = sc.beq_k" in shared and shared.count("sc.noise") == 2

# Paired filters may use different inputs but must share controls and clock.
sample = """class test : public dsp {
virtual void instanceClear() {}
void compute(int count) {
        for (int i0 = 0; i0 < count; i0++) {
            float l = mxNativeBQ0(input0[i0], f, rq, db, tick);
            float x = input1[i0];
            float r = mxNativeBQ1(x, f, rq, db, tick);
		}
}
};"""
kinds = {"mxNativeBQ0": "Peak", "mxNativeBQ1": "Peak"}
def packed(text):
    return "mxbiquad::Stereo" in bind(text, "test", kinds)

assert packed(sample)
assert not packed(sample.replace("input1[i0]", "l"))
assert not packed(sample.replace("input1[i0]", "unknown(input1[i0])"))
assert not packed(sample.replace("x, f", "x, g"))
assert not packed(sample.replace("tick);", "otherTick);", 1))
assert not packed(sample.replace("float x", "f = gain;\n            float x"))
assert not packed(sample.replace("float x", "input0[i0] = gain;\n            float x").replace("input1", "input0"))
assert "mxPair" not in bind(sample, "test", kinds, vectorize=False)


# The compiler is selected before its first invocation. Neither a compiler
# error nor an unsupported generated layout authorizes another compilation.
check = TestCase()
with tempfile.TemporaryDirectory() as tmp:
    project = Path(tmp)
    gen = project / "build/faust"
    gen.mkdir(parents=True)
    synthdefs = project / "build/synthdefs"
    synthdefs.mkdir()
    controls = synthdefs / "d0.controls"
    for invalid in ("gain invalid", "gain nan", "gain inf", "gain 1\ngain 2"):
        controls.write_text(invalid, encoding="utf-8")
        with check.assertRaisesRegex(ValueError, "d0: contrôle"):
            portable_defs.write_metas(project)
    controls.write_text("gain 0.5", encoding="utf-8")
    known = portable_defs.write_metas(project)
    assert known == {"d0": {"gain": 0.5}}
    dsp = gen / "d0.dsp"
    dsp.write_text(source, encoding="utf-8")
    args = (project, known, "faust", ".", project)
    model = project / "model.json"
    model.write_text("{}", encoding="utf-8")
    with patch("compile_options.version", side_effect=["Faust 2.95.5", "g++ 13.1.0", "translator revision"]):
        record = new_record(model, "windows-x64", "faust", "g++", project)
    assert record["qualification"] is None and record["modelSha256"] == sha256(model)
    with patch("portable_defs.run", side_effect=subprocess.CalledProcessError(1, ["faust"])) as run:
        with check.assertRaises(subprocess.CalledProcessError):
            portable_defs.compile_faust(*args, record=record)
        assert run.call_count == 1 and "d0_native.dsp" in run.call_args.args
        assert record["faust"] == []

    def invalid_layout(*args, **kwargs):
        (project / "d0.hpp").write_text("invalid generated C++", encoding="utf-8")

    with patch("portable_defs.run", side_effect=invalid_layout) as run:
        with check.assertRaisesRegex(RuntimeError, "d0: disposition"):
            portable_defs.compile_faust(*args, record=record)
        assert run.call_count == 1 and "d0_native.dsp" in run.call_args.args
        candidate = gen / "d0_native.dsp"
        # Faust completed, even though its post-generation binding failed. Such a build cannot be published.
        assert record["faust"] == [dict(argv=list(map(str, run.call_args.args)), source=candidate.name,
                                        sourceSha256=sha256(candidate), cwd=str(gen))]
        assert sha256(candidate) != sha256(dsp)

    dsp.write_text('process = hslider("gain", 0.5, 0, 1, 0.1);', encoding="utf-8")
    with patch("portable_defs.run") as run:
        assert portable_defs.compile_faust(*args, record=record) == [{"gain": 0.5}]
        assert run.call_count == 1 and "d0.dsp" in run.call_args.args
        assert record["faust"][-1] == dict(argv=list(map(str, run.call_args.args)), source=dsp.name,
                                          sourceSha256=sha256(dsp), cwd=str(gen))

    # The split EQ compiles two different effective sources: preserve both commands and hashes.
    dsp.write_text(eq, encoding="utf-8")

    def generated(*args, **kwargs):
        Path(args[-1]).write_text("generated C++", encoding="utf-8")

    with (patch("portable_defs.run", side_effect=generated) as run,
          patch("portable_defs.native_biquads.bind", side_effect=lambda code, *args, **kwargs: code),
          patch("portable_defs.eq_controls.bind", side_effect=lambda code, *args: code)):
        assert portable_defs.compile_faust(project, {"d0": {"eqBand1Enabled": 0}}, "faust", ".", project,
                                           record=record) == [{"eqBand1Enabled": 0}]
        assert run.call_count == 2
        for entry, name, call in zip(record["faust"][-2:], ("d0Controls.dsp", "d0_native.dsp"), run.call_args_list):
            assert entry == dict(argv=list(map(str, call.args)), source=name, sourceSha256=sha256(gen / name), cwd=str(gen))

    with patch("portable_defs.run") as run:
        native_args = ["g++", "-O3", "-ffp-contract=off", "-mavx2", "source.cpp", "-o", project / "mix.dll"]
        run_native(record, run, native_args, "avx2")
        assert run.call_args.args == tuple(native_args)
        assert record["native"][-1]["argv"] == list(map(str, native_args))
        record_generated(record, [project / "d0.hpp", gen / "d0Controls.hpp"])
        assert record["generated"] == {"d0.hpp": sha256(project / "d0.hpp"),
                                       "d0Controls.hpp": sha256(gen / "d0Controls.hpp")}
        path = project / "compile-options.json"
        digest = write_record(record, path)
        assert digest == sha256(path) and json.loads(path.read_bytes()) == record
        info = dict(compileOptionsSha256=digest, modelSha256=sha256(model))
        verify_compile_options(project, info)
        path.write_text("{}", encoding="utf-8")
        with check.assertRaisesRegex(RuntimeError, "Empreinte des options"):
            verify_compile_options(project, info)
