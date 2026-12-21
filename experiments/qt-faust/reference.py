"""Generate two NRT scores per DSP configuration and compare equal-duration renders."""
import ctypes
import json
import re
import subprocess
import wave
from pathlib import Path
from statistics import median

import numpy as np


def time_process(command):
    with subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT) as p:
        try:
            log = p.communicate(timeout=90)[0].decode(errors="replace")
        except subprocess.TimeoutExpired:
            p.kill()
            print(p.communicate()[0].decode(errors="replace")[-2000:])
            raise
        if p.returncode or re.search(r"FAILURE IN SERVER|exception in GraphDef|NRT synthesis failed|ERROR:", log, re.I):
            raise RuntimeError(f"{command} exit {p.returncode:#x} sizes {[(str(f),f.stat().st_size) for f in Path.cwd().glob('*.raw')]} {log[-1850:]}")
        times = [ctypes.c_ulonglong() for _ in range(4)]
        if not ctypes.windll.kernel32.GetProcessTimes(ctypes.c_void_p(int(p._handle)),
                                                     *(ctypes.byref(t) for t in times)):
            raise ctypes.WinError()
        return sum(t.value for t in times[2:]) * 1e-7


def render(root, src, sc, signal):
    defs = json.loads((root / "engine/src/contract/sc-dsp.json").read_text(encoding="utf-8"))
    script = (src / "reference.scd").read_text(encoding="utf-8")
    for marker, key in [("__EQ__", "scmixer.djeq"), ("__VCF__", "scmixer.djvcf")]:
        effect = next(e for e in defs["effects"] if e["id"] == key)
        expr = effect["expression"]
        for param in effect["parameters"]:
            expr = re.sub(r"\b" + re.escape(param["name"]) + r"\b", str(float(param["default"])), expr)
        script = script.replace(marker, expr)
    # NRT has no telemetry receiver. Retain the analysis UGens and write control buses.
    probes = (root / "engine/sc/lane-spectrum.scd").read_text(encoding="utf-8")
    for name, bus in [("loudness", 0), ("spectrum", 4)]:
        token = f"SendReply.kr({'clock' if not bus else 'tick'}, '/mx/lane-{name}',"
        if probes.count(token) != 1:
            raise RuntimeError(f"Check the {name} probe contract")
        probes = probes.replace(token, f"Out.kr({bus},")
    Path("lane-spectrum.scd").write_text(probes, encoding="utf-8")
    Path("ref.scd").write_text(script, encoding="utf-8")
    time_process([sc, "-D", Path("ref.scd").resolve().as_posix()])
    with wave.open("audio.wav", "wb") as wav:
        wav.setparams((8, 4, 48000, 0, "NONE", ""))
        wav.writeframes(np.tile(np.rint(signal * 2**31).astype("<i4"), (384, 1)).tobytes())
    for mode in ("flat", "vcf"):
        baseline = None
        cpu = {"direct": [], "bus": []}
        for route in ["bus", "direct", "direct", "bus", "bus", "direct"]:
            file = Path(f"sc-{mode}-{route}.raw")
            seconds = time_process([sc.with_name("scsynth.exe"), "-i", "8", "-o", "4", "-z", "64",
                                    "-Z", "256", "-U", sc.parent / "plugins", "-w", "2048", "-m", "131072", "-D", "0", "-N",
                                    mode + "-" + route + ".osc", "audio.wav", file, "48000", "RAW", "float"])
            values = np.fromfile(file, dtype="<f4").reshape(-1, 4)
            if not 393216 <= len(values) <= 393472 or not np.isfinite(values).all() or not values.any(axis=0).all():
                raise RuntimeError(f"Invalid SC output {file}, {values.shape}")
            data = values[196608:393216]
            if baseline is not None and not np.array_equal(data, baseline):
                raise RuntimeError(f"SC routing delta {np.abs(data-baseline).max()}")
            baseline = data
            cpu[route].append(seconds)
        print("SC_NRT", mode, cpu, {r: median(t) for r, t in cpu.items()}, flush=True)
