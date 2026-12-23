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
            layout = {"verticalEq": True, "labels": {"presence": "Prés.", "mid": 'Méd. "M"'}}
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
                dict(layout={"verticalEq": 1}),
                dict(layout={"labels": {"unknown": "x"}}),
                dict(layout={"labels": {"mid": "A" * 13}}),
                dict(layout={"labels": {"mid": "A\nB"}}),
                dict(icon="not-an-icon"),
                dict(icon=base64.b64encode(ico.read_bytes()[:20]).decode("ascii")),
                dict(scmixerVersion="0.2.34\""),
            ]:
                with self.assertRaises(ValueError):
                    generate(json.dumps(data | patch_data), out)

    def test_touchosc_generates_native_controls(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            items = {"s0.level": {"frame": [14, 35, 40, 100], "shape": "vertical", "inverted": True},
                     "s1.probe": {"frame": [120, 35, 160, 122], "shape": ""}}
            layout = {"width": 320, "height": 210, "items": items, "decorations": [
                {"frame": [10, 5, 300, 20], "text": 'Mixxx « Master »'}
            ]}
            data = dict(first=[9, 1, 3], strips=[DEFAULT] * 3, layout={"touchosc": layout})
            generate(json.dumps(data), out)
            generated = (out / "TouchOscProfile.h").read_text()
            self.assertIn('{"s0.level", {QRectF(14, 35, 40, 100), "vertical", QColor(), true}', generated)
            self.assertIn('{"s1.probe", {QRectF(120, 35, 160, 122)', generated)
            self.assertNotIn("touchosc", bytes.fromhex((out / "Profile.h").read_text()
                                                     .split('layoutJsonHex[]="')[1].split('"')[0]).decode())
            for key, item in [
                ("s3.probe", items["s1.probe"]),
                ("s1.probe", items["s1.probe"] | {"shape": "dial"}),
                ("s1.probe", items["s1.probe"] | {"inverted": True}),
                ("s1.probe", items["s1.probe"] | {"frame": [120, 35, 160, 40]}),
                ("s0.level", items["s0.level"] | {"frame": [300, 35, 40, 100]}),
            ]:
                bad = layout | {"items": items | {key: item}}
                with self.assertRaises(ValueError):
                    generate(json.dumps(data | {"layout": {"touchosc": bad}}), out)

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

    def test_studio_keeps_widget_positions_and_rejects_collisions(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            compressor = [2, 0, 1, 250, 4000] + [1, 0] * 8 + [0, -20, 1, .25, 10, 100, 1, 0, 0] * 3
            data = dict(first=[9, 1, 3], strips=[DEFAULT] * 3, program=[[compressor]])
            studio = {"s0.gain": [2, 1, "dial"], "s0.c0.low.thresholdDb": [2, 1, "vertical"]}
            generate(json.dumps(data | {"layout": {"studio": studio}}), out)
            manifest = json.loads((out / "model.json").read_text())
            self.assertEqual(manifest["layout"]["studio"], studio)
            for invalid in (
                studio | {"s0.level": [2, 1, "horizontal"]},
                studio | {"s0.level": [8, 1, "horizontal"]},
                studio | {"s0.level": [3, 1, "code"]},
                studio | {"s4.gain": [3, 1, "dial"]},
                studio | {"s0.air": [3, 1, "dial"]},
                studio | {"s0.c1.low.attackMs": [3, 1, "dial"]},
                studio | {"s0.cue": [3, 1, "dial"]},
            ):
                with self.assertRaises(ValueError):
                    generate(json.dumps(data | {"layout": {"studio": invalid}}), out)

    def test_portable_build_requires_model_revisions(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            data = dict(format="scmixer.mixer.v2", first=[9, 1, 3], strips=[DEFAULT] * 3)
            with self.assertRaisesRegex(ValueError, "révisions"):
                generate(json.dumps(data), out, require_export=True)
            data["model"] = dict(id="preset-48", revision="a" * 64, layoutRevision="b" * 64)
            data["layout"] = dict(console=True, arrangement="compression",
                                  studio={"s0.gain": [0, 0, "dial", {"size": "small", "font": 14}]})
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
