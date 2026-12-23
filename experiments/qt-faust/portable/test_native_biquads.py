"""Regression checks independent of the exported model."""
import subprocess
import tempfile
from pathlib import Path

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
