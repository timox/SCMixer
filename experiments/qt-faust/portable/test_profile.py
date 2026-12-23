import base64
import json
import os
from contextlib import chdir
from unittest.mock import patch
from version import stamp
from pathlib import Path
import tempfile
import unittest

from profile_data import DEFAULT, generate

ICON = Path(__file__).resolve().parents[3] / "desktop/resources/scmixer.ico"


class ProfileTest(unittest.TestCase):
    def test_versioned_retry(self):
        with tempfile.TemporaryDirectory() as tmp, chdir(tmp), patch("version.subprocess.run"), patch.dict(
            os.environ, GITHUB_RUN_NUMBER="42", GITHUB_RUN_ATTEMPT="1", GITHUB_SHA="a"*40,
            GITHUB_RUN_ID="123", GITHUB_OUTPUT="outputs"
        ):
            folder = Path(".")
            generate("", folder)
            first = stamp(folder)
            self.assertIn("4x2-input-from-Mixxx-2EQ-output-Master-and-Cue",first.name)
            self.assertTrue(first.name.endswith("-build.42.exe"))
            os.environ["GITHUB_RUN_ATTEMPT"] = "2"
            retry = stamp(folder)
            self.assertEqual(retry.name, first.stem + "-r2.exe")
            self.assertIn(retry.name, Path("version.rc").read_text())
            self.assertEqual(json.loads(Path("build.json").read_text())["fileVersion"][-1], 42)

    def test_public_name(self):
        with tempfile.TemporaryDirectory() as tmp:
            out=Path(tmp)
            generate("", out, "Console 2 - Test")
            self.assertEqual(json.loads((out/"model.json").read_text())["name"], "Console 2 - Test")
            self.assertIn("Console 2 - Test", (out/"Profile.h").read_text())
            for bad in ["../other", "x\ny", 'a"b', " ", "-tag"]:
                with self.assertRaises(ValueError):
                    generate("", out, bad)

    def test_mixer_export(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            data = dict(format="scmixer.mixer4.v1", first=[9, 11, 13, 15, 3, 1], strips=[DEFAULT]*6)
            generate(json.dumps(data), out)
            self.assertIn("{9, 11, 13, 15, 3, 1}", (out / "Profile.h").read_text())
            for patch_data in [dict(format="unknown"), dict(script="ignored"), dict(first=[1, 3])]:
                with self.assertRaises(ValueError):
                    generate(json.dumps(data | patch_data), out)

    def test_custom_layout_and_icon(self):
        with tempfile.TemporaryDirectory() as tmp, chdir(tmp), patch("version.subprocess.run"), patch.dict(
            os.environ, GITHUB_RUN_NUMBER="42", GITHUB_RUN_ATTEMPT="1", GITHUB_SHA="a"*40,
            GITHUB_RUN_ID="123", GITHUB_OUTPUT="outputs"
        ):
            out = Path(".")
            ico = ICON
            icon = base64.b64encode(ico.read_bytes()).decode("ascii")
            layout = {"interface": {"knob": "arc"}, "labels": {"presence": "Prés.", "mid": 'Méd. "M"'}}
            data = dict(format="scmixer.mixer4.v1", first=[1, 3, 5, 7, 1, 3], strips=[DEFAULT]*6,
                        layout=layout, icon=icon, scmixerVersion="0.2.34", modelName="Mixxx · Écoute")
            generate(json.dumps(data), out)
            stamp(out)
            model = json.loads((out / "model.json").read_text())
            self.assertEqual(model["layout"], layout)
            self.assertEqual(model["displayName"], "Mixxx · Écoute")
            self.assertEqual(model["scmixerVersion"], "0.2.34")
            self.assertEqual((out / "portable.ico").read_bytes(), ico.read_bytes())
            self.assertIn('1 ICON "portable.ico"', (out / "version.rc").read_text())
            for patch_data in [
                dict(layout={"verticalEq": True}),
                dict(layout={"console": True}),
                dict(layout={"labels": {"unknown": "x"}}),
                dict(layout={"labels": {"mid": "A" * 13}}),
                dict(layout={"labels": {"mid": "A\nB"}}),
                dict(icon="not-an-icon"),
                dict(icon=base64.b64encode(ico.read_bytes()[:20]).decode("ascii")),
                dict(scmixerVersion="0.2.34\""),
            ]:
                with self.assertRaises(ValueError):
                    generate(json.dumps(data | patch_data), out)

    def test_interface_and_constants_reach_the_header(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            compressor = [2, 0, 1, 250, 4000] + [1, 0] * 8 + [0, -20, 1, .25, 10, 100, 1, 0, 0] * 3
            bricks = {"knob": "drag", "fader": "wide", "probe": "spectrum", "tabs": ["Compression", "Filtre"],
                      "dsp": {"multiband": {"tab": 1, "knob": "stepper"}, "vcf": {"tab": 2}, "output": {"fader": "bars"}},
                      "constants": ["eq.body", "multiband.low.attackMs", "vcf.enabled"]}
            constants = [{"strip": "Platine 1", "stage": "SC-DSP - DJ VCF",
                          "settings": {"lowMix": 1, "model": "LPF", "enabled": True}}]
            data = dict(first=[9, 1, 3], strips=[DEFAULT] * 3, constants=constants,
                        program=[[[0, 1, 1, 0, 0, 0, 0], [1, 1, 1, 1000, .707], compressor]],
                        layout={"interface": bricks})
            generate(json.dumps(data), out)
            header = (out / "Profile.h").read_text()
            hexed = lambda name: json.loads(bytes.fromhex(header.split(name + '[]="')[1].split('"')[0]))
            self.assertEqual(hexed("layoutJsonHex")["interface"], bricks)
            self.assertEqual(hexed("constantsJsonHex"), constants)
            self.assertFalse((out / "TouchOscProfile.h").exists())
            self.assertIn("hasOutputEq=false", header)
            eq = [{"lowFreq": 120, "band1Enabled": True, "band1Name": "Kick"}, {}]
            generate(json.dumps(data | {"outputEq": eq}), out)
            header = (out / "Profile.h").read_text()
            self.assertIn("hasOutputEq=true", header)
            self.assertEqual(hexed("outputEqJsonHex"), eq)
            self.assertIn("lowRs", hexed("eqContractJsonHex")["controls"])
            for bad in ([{}], [{"lowFreq": 5}, {}], [{"band1Enabled": 1}, {}], [{"unknown": 1}, {}],
                        [{"band1Name": "a\nb"}, {}], [{"lowMidFreq": 5000}, {}]):
                with self.assertRaises(ValueError):
                    generate(json.dumps(data | {"outputEq": bad}), out)
            for bad in (
                bricks | {"knob": "dial"},
                bricks | {"probe": "scope"},
                bricks | {"tabs": ["A", "A"]},
                bricks | {"tabs": ["x" * 25]},
                bricks | {"dsp": {"multiband": {"tab": 3}}},
                bricks | {"dsp": {"mix": {"tab": 1}}},
                bricks | {"dsp": {"eq": {"color": "#ffffff"}}},
                bricks | {"constants": ["eq.body", "eq.body"]},
                bricks | {"constants": ["eq.unknown"]},
                bricks | {"extra": True},
            ):
                with self.assertRaises(ValueError):
                    generate(json.dumps(data | {"layout": {"interface": bad}}), out)
            no_multiband = data | {"program": [[[0, 1, 1, 0, 0, 0, 0]]]}
            with self.assertRaises(ValueError):
                generate(json.dumps(no_multiband | {"layout": {"interface": {"constants": ["multiband.enabled"]}}}), out)
            for bad in ([{"strip": "P", "stage": "S"}], [{"strip": "P", "stage": "S", "settings": {"k": [1]}}],
                        [{"strip": "P", "stage": "S", "settings": {"k": "a\nb"}}]):
                with self.assertRaises(ValueError):
                    generate(json.dumps(data | {"constants": bad}), out)

    def test_ordered_program_and_layout_are_independent(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            data = dict(format="scmixer.mixer.v2", first=[9, 15, 1, 3], strips=[DEFAULT]*4,
                        program=[[[1,1,1,1500,.707],[0,1,1,1,2,3,4],[0,0,1,0,0,0,-6]], []],
                        stripScales=[.5, 1], layout={"columnOrder":[1,0], "columnLabels":{"0":"Mixxx"}})
            generate(json.dumps(data), out)
            manifest = json.loads((out/"model.json").read_text())
            self.assertEqual(len(manifest["inputs"]), 2)
            self.assertEqual(manifest["program"], data["program"])
            self.assertEqual(manifest["layout"]["columnOrder"], [1,0])
            self.assertIn("inputStrips=2", (out/"Profile.h").read_text())
            for patch_data in [dict(program=[[["arbitrary"]], []]), dict(layout={"columnOrder":[0,0]}),
                               dict(stripScales=[.5])]:
                with self.assertRaises(ValueError):
                    generate(json.dumps(data | patch_data), out)

    def test_portable_build_requires_model_revisions(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            data = dict(format="scmixer.mixer.v2", first=[9, 1, 3], strips=[DEFAULT] * 3)
            with self.assertRaisesRegex(ValueError, "révisions"):
                generate(json.dumps(data), out, require_export=True)
            data["model"] = dict(id="preset-48", revision="a" * 64, layoutRevision="b" * 64)
            data["layout"] = dict(interface={"tabs": ["Égalisation"], "dsp": {"eq": {"tab": 1}}})
            generate(json.dumps(data), out, require_export=True)
            manifest = json.loads((out / "model.json").read_text())
            self.assertEqual(manifest["model"], data["model"])
            self.assertEqual(manifest["layout"], data["layout"])

    def test_numeric_only(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            data = dict(first=[13, 9, 11, 15, 3, 5], strips=[DEFAULT.copy() for _ in range(6)])
            data["strips"][0][4] = -9
            data["strips"][2][10] = 1
            data["strips"][4][9] = 1
            generate(json.dumps(data), out)
            manifest = json.loads((out / "model.json").read_text())
            self.assertEqual(manifest["inputs"][0]["settings"][4], -9)
            self.assertTrue(manifest["inputs"][2]["cue"])
            self.assertEqual(manifest["outputs"][0]["settings"][9], 1)
            self.assertEqual(manifest["outputs"][1]["first"], 5)
            self.assertIn("{13, 9, 11, 15, 3, 5}", (out / "Profile.h").read_text())
            for value in ["};", True, -31, 7, float("nan")]:
                data["strips"][0][4] = value
                with self.assertRaises(ValueError):
                    generate(json.dumps(data), out)
            data["strips"][0][4] = 0
            data["first"][1] = 12
            with self.assertRaises(ValueError):
                generate(json.dumps(data), out)


if __name__ == "__main__":
    unittest.main()
