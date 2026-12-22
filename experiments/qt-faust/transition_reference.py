"""Prepare the shared stimulus and a scsynth NRT score for parameter transitions."""

import argparse
import json
import math
import re
import struct
import wave
from pathlib import Path

FRAMES = 393216
CHANNELS = 8
BLOCK = 64


def load_plan(path):
    events = []
    previous = 0
    known = {
        "bassDb", "bodyDb", "presenceDb", "airDb", "centerHz", "filterQ",
        "lowMix", "bandMix", "highMix", "cycleHz", "sweepOct",
    }
    for line_number, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        fields = line.split()
        if len(fields) != 4:
            raise ValueError(f"{path}:{line_number}: expected four columns")
        frame, deck, parameter, value = int(fields[0]), int(fields[1]), fields[2], float(fields[3])
        if not (BLOCK <= frame < FRAMES and frame % BLOCK == 0 and frame >= previous):
            raise ValueError(f"{path}:{line_number}: invalid or unordered frame")
        if deck not in {-1, 0, 1, 2, 3} or parameter not in known or not math.isfinite(value):
            raise ValueError(f"{path}:{line_number}: invalid target or value")
        events.append((frame, deck, parameter, value))
        previous = frame
    if not events:
        raise ValueError(f"{path}: empty transition plan")
    return events


def write_stimulus(path):
    with wave.open(str(path), "wb") as output:
        output.setparams((CHANNELS, 4, 48000, FRAMES, "NONE", "not compressed"))
        for frame in range(FRAMES):
            phase = frame % 1024
            row = []
            for channel in range(CHANNELS):
                value = (
                    0.03 * math.sin((channel * 5 + 2) * 2 * math.pi * phase / 1024 + 0.05 * channel)
                    + 0.00231 * math.sin((channel * 11 + 57) * 2 * math.pi * phase / 1024 + 0.42)
                    + 0.007 * math.cos((channel * 43 + 113) * 2 * math.pi * phase / 1024)
                )
                row.append(max(-(2**31), min(2**31 - 1, round(value * 2**31))))
            output.writeframesraw(struct.pack("<8i", *row))


def effect(contract, key):
    item = next(item for item in contract["effects"] if item["id"] == key)
    names = [parameter["name"] for parameter in item["parameters"]]
    defaults = {parameter["name"]: float(parameter["default"]) for parameter in item["parameters"]}
    return item["expression"], names, defaults


def number(value):
    return format(value, ".17g")


def write_score_script(path, contract, events):
    eq_expression, eq_names, eq_defaults = effect(contract, "scmixer.djeq")
    vcf_expression, vcf_names, vcf_defaults = effect(contract, "scmixer.djvcf")
    controls = eq_names + vcf_names
    defaults = {**eq_defaults, **vcf_defaults}
    arguments = ", ".join(["inBus=4", "outMaster=12", "outCue=14", "cue=0"]
                          + [f"{name}={number(defaults[name])}" for name in controls])
    changes = []
    for frame, deck, parameter, value in events:
        targets = range(4) if deck < 0 else [deck]
        for target in targets:
            changes.append(f'messages.add([{number(frame / 48000)}, [\\n_set, {100 + target}, \\{parameter}, {number(value)}]]);')
    vcf_expression = re.sub(r"\binput\b", "eq", vcf_expression)
    script = f'''(
var path = thisProcess.nowExecutingPath.dirname;
var deck = SynthDef(\\transitionDeck, {{ |{arguments}|
    var input = In.ar(inBus, 2);
    var eq = {eq_expression};
    var signal = {vcf_expression};
    signal = signal * 0.7071067811865475;
    Out.ar(outMaster, signal);
    Out.ar(outCue, signal * cue);
}});
var output = SynthDef(\\transitionOutput, {{
    Out.ar(0, In.ar(12, 2) ++ In.ar(14, 2));
}});
var messages = List.new;
messages.add([0.0, [\\d_recv, deck.asBytes]]);
messages.add([0.0, [\\d_recv, output.asBytes]]);
messages.add([0.0, [\\g_new, 1, 0, 0]]);
4.do {{ |index|
    messages.add([0.0, [\\s_new, \\transitionDeck, 100 + index, 1, 1,
        \\inBus, 4 + (index * 2), \\cue, if(index == 0) {{ 1 }} {{ 0 }}]]);
}};
messages.add([0.0, [\\s_new, \\transitionOutput, 200, 1, 1]]);
{chr(10).join(changes)}
messages.add([{number((FRAMES + BLOCK) / 48000)}, [\\n_free, 1]]);
Score.write(messages.asArray, path +/+ "transition.osc", (tempo: 1));
0.exit;
)
'''
    for name in controls:
        if not re.search(rf"\b{re.escape(name)}\b", script):
            raise ValueError(f"parameter {name} disappeared from generated SynthDef")
    path.write_text(script, encoding="utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path, help="SCMixer repository root")
    parser.add_argument("build", type=Path, help="experiment build directory")
    parser.add_argument("--plan", type=Path)
    args = parser.parse_args()
    root = args.root.resolve()
    build = args.build.resolve()
    build.mkdir(parents=True, exist_ok=True)
    plan_path = (args.plan or Path(__file__).with_name("transitions.tsv")).resolve()
    events = load_plan(plan_path)
    contract = json.loads((root / "engine/src/contract/sc-dsp.json").read_text(encoding="utf-8"))
    write_stimulus(build / "transition-input.wav")
    write_score_script(build / "transition-reference.scd", contract, events)
    print(build / "transition-input.wav")
    print(build / "transition-reference.scd")


if __name__ == "__main__":
    main()
