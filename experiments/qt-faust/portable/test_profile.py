import base64
import copy
import json
import os
import re
import tempfile
import unittest
from contextlib import chdir
from pathlib import Path
from unittest.mock import patch

from graph_data import build_tables
from lean import narrow, once_per_block
from profile_data import DEFAULT_MODEL, families, probe_points, stored_values, generate
from sc_plan import write_plan
from version import stamp

ICON = Path(__file__).resolve().parents[3] / "desktop/resources/scmixer.ico"
REFERENCE = dict(id="preset-3", revision="a" * 64, layoutRevision="b" * 64)


def default():
    return json.loads(DEFAULT_MODEL.read_text(encoding="utf-8"))


def header(folder):
    return (folder / "Model.h").read_text(encoding="utf-8")


def hex_field(folder, name):
    line = next(l for l in header(folder).splitlines() if f" {name}[]" in l)
    return json.loads(bytes.fromhex(line.split('"')[1]))


def controls_of(graph):
    """Faust controls read by each SynthDef, as portable_defs.py returns them: the arguments of its first use."""
    result = [dict() for _ in graph["defs"]]
    for lane in graph["lanes"]:
        for op in lane["ops"]:
            if "def" in op:
                result[op["def"]].update({k: v for k, v in op.get("args", {}).items()})
    return result


class ProfileTest(unittest.TestCase):
    def test_versioned_retry(self):
        with tempfile.TemporaryDirectory() as tmp, chdir(tmp), patch("version.subprocess.run"), patch.dict(
            os.environ, GITHUB_RUN_NUMBER="42", GITHUB_RUN_ATTEMPT="1", GITHUB_SHA="a"*40,
            GITHUB_RUN_ID="123", GITHUB_OUTPUT="outputs"
        ):
            folder = Path(".")
            generate("", folder)
            first = stamp(folder)
            self.assertIn("4x2-input-from-Mix-2EQ-output-Master-and-Cue", first.name)
            self.assertTrue(first.name.endswith("-build.42.exe"))
            os.environ["GITHUB_RUN_ATTEMPT"] = "2"
            retry = stamp(folder)
            self.assertEqual(retry.name, first.stem + "-r2.exe")
            self.assertIn(retry.name, Path("version.rc").read_text())
            self.assertEqual(json.loads(Path("build.json").read_text())["fileVersion"][-1], 42)

    def test_public_name(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            generate("", out, "Console 2 - Test")
            self.assertEqual(json.loads((out/"model.json").read_text())["name"], "Console 2 - Test")
            self.assertIn("Console 2 - Test", header(out))
            for bad in ["../other", "x\ny", 'a"b', " ", "-tag"]:
                with self.assertRaises(ValueError):
                    generate("", out, bad)

    def test_compact_payload_from_scmixer(self):
        import base64, gzip
        data = default() | dict(model=REFERENCE)
        packed = gzip.compress(json.dumps(data, separators=(",", ":")).encode())
        compact = "scmixer.gz64:" + base64.b64encode(packed).decode()
        with tempfile.TemporaryDirectory() as tmp:
            a, b = Path(tmp)/"a", Path(tmp)/"b"
            a.mkdir(); b.mkdir()
            self.assertEqual(generate(compact, a, require_export=True), generate(json.dumps(data), b, require_export=True))
            self.assertEqual((a/"model.json").read_text(), (b/"model.json").read_text())
            for bad in ["scmixer.gz64:%%%", "scmixer.gz64:" + base64.b64encode(packed[:40]).decode()]:
                with self.assertRaises(ValueError):
                    generate(bad, a, require_export=True)

    def test_graph_reaches_the_header_and_the_manifest(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            data = default() | dict(model=REFERENCE, modelName="Mes « platines » \"4\"")
            # Lane names accepted by SCMixer, including characters outside the BMP.
            data["graph"]["lanes"][0]["name"] = "🎧 Platine 1"
            graph = generate(json.dumps(data), out, require_export=True)
            self.assertEqual(hex_field(out, "graphJsonHex"), graph)
            self.assertEqual(hex_field(out, "layoutJsonHex"), {})
            manifest = json.loads((out / "model.json").read_text(encoding="utf-8"))
            self.assertEqual(manifest["model"], REFERENCE)
            self.assertEqual(manifest["graph"], graph)
            self.assertEqual(bytes.fromhex(header(out).split('displayNameHex[]="')[1].split('"')[0]).decode(),
                             data["modelName"])

    def test_portable_build_requires_an_export(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            with self.assertRaises(ValueError):
                generate(json.dumps(default()), out, require_export=True)
            for bad in [dict(format="scmixer.mixer.v2"), dict(script="ignored"), dict(model=dict(REFERENCE, id="x")),
                        dict(scmixerVersion="1.0;rm")]:
                with self.assertRaises(ValueError):
                    generate(json.dumps(default() | bad), out)

    def test_hand_edited_graph_is_refused(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            edits = [
                lambda g: g["lanes"][0].update(width=17),
                lambda g: g["lanes"][0].update(inputs=[1]),
                # An audio file has no physical input, and only says whether it loops: its path stays on the computer.
                lambda g: g["lanes"][0].update(file=dict(loop=True)),
                lambda g: g["lanes"][0].update(inputs=[], file=dict(loop=True, path="C:/a.wav")),
                lambda g: g["lanes"][0].update(inputs=[]),
                lambda g: g["lanes"][0]["ops"][1].update(bus=4),
                lambda g: g["lanes"][0]["ops"][1].update(def_=0) or g["lanes"][0]["ops"][1].pop("def"),
                lambda g: g["lanes"][0]["ops"][1]["args"].update(freq=float("nan")),
                lambda g: g["lanes"][0]["ops"][1]["args"].update({"x;y": 1}),
                lambda g: g["lanes"][0]["destinations"][0].update(lane="lane-missing"),
                lambda g: g.update(order=g["order"][:-1]),
                lambda g: g["lanes"][0].update(id="lane src"),
                # Two sources on the same physical channels: DevicePanel would refuse their ports.
                lambda g: g["lanes"][1].update(inputs=list(g["lanes"][0]["inputs"])),
                # Master and Cue on the same physical pair: DevicePanel would refuse their output ports.
                lambda g: next(l for l in g["lanes"] if l.get("outputId") == "cue")["destinations"][0].update(
                    physical=next(l for l in g["lanes"] if l.get("outputId") == "master")["destinations"][0]["physical"]),
            ]
            for edit in edits:
                data = default()
                edit(data["graph"])
                with self.assertRaises(ValueError):
                    generate(json.dumps(data), out)

    def test_execution_order_respects_dependencies(self):
        data = default()
        graph = data["graph"]
        first, second = graph["order"][:2]
        # Independent sources can be reordered; the imported plan is retained.
        graph["order"][:2] = [second, first]
        graph["lanes"][0]["sidechain"] = second
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            self.assertEqual(generate(json.dumps(data), out)["order"], graph["order"])
        edits = [
            ("destination before source", lambda g: g["order"].reverse(), "doit être calculé avant"),
            ("self-loop", lambda g: g["lanes"][0]["destinations"].append(dict(lane=first)), "doit être calculé avant"),
            ("sidechain after source", lambda g: g["lanes"][1].update(sidechain=first), "commande externe .* calculée trop tard"),
            ("duplicate lane", lambda g: g["order"].__setitem__(1, second), "Ordre de calcul"),
            ("invalid lane id", lambda g: g["order"].__setitem__(1, []), "Ordre de calcul"),
        ]
        for description, edit, message in edits:
            with self.subTest(description=description), tempfile.TemporaryDirectory() as tmp:
                invalid = default()
                invalid["graph"]["order"][:2] = [second, first]
                edit(invalid["graph"])
                out = Path(tmp)
                with self.assertRaisesRegex(ValueError, message):
                    generate(json.dumps(invalid), out)
                self.assertEqual(list(out.iterdir()), [])

    def test_recording_is_refused_before_build_data(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            data = default()
            data["graph"]["lanes"][0]["ops"].insert(0, dict(kind="laneRecord", bus=0))
            with self.assertRaisesRegex(ValueError, "enregistrement non disponible"):
                generate(json.dumps(data), out)
            self.assertEqual(list(out.iterdir()), [])

    def test_spectrogram_at_entry_preserves_control_keys(self):
        graph = default()["graph"]
        entry = "entry:" + next(lane["id"] for lane in graph["lanes"] if lane["kind"] != "source")
        layout = dict(interface=dict(
            theme=dict(name="Nuit", font="Verdana", text="#ffffff", track="#445566", surface="#112233", accent="#22ddff"),
            stacks={"s0": ["mix", "step:" + graph["lanes"][0]["ops"][1]["id"]]}, knob="ticks",
            pages={"0": dict(elements={"#1": dict(kind="spectrogram", lane="o0", at=entry)})},
            probes={"o0": [entry]}, probeModes={"o0": {entry: "spectrogram"}}))
        points = probe_points(graph, layout)
        self.assertEqual(len(points), 1)
        original = build_tables(graph, controls_of(graph))
        measured = build_tables(graph, controls_of(graph), points)
        self.assertEqual(original["keys"], measured["keys"])
        self.assertEqual(measured["measured"].count(0), 1)
        self.assertEqual(measured["measured"][measured["lanes"][points[0][0]][3]], 0)
        with tempfile.TemporaryDirectory() as tmp:
            generate(json.dumps(default() | dict(layout=layout)), Path(tmp))
            self.assertEqual(hex_field(Path(tmp), "layoutJsonHex"), layout)

    def test_measure_identity_survives_compiler_order(self):
        graph = default()["graph"]
        ops = graph["lanes"][0]["ops"]
        step = ops[2]["id"]
        layout = dict(interface=dict(probes={"s0": ["op:" + step]}))
        self.assertEqual(probe_points(graph, layout), [(0, 2)])
        ops[1], ops[2] = ops[2], ops[1]
        self.assertEqual(probe_points(graph, layout), [(0, 1)])

    def test_layout_follows_the_families_of_the_graph(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            graph = default()["graph"]
            known = families(graph)
            eq = next(f for f in known if f.startswith("variant."))
            layout = dict(interface=dict(knob="needle", fader="led", tabs=["Effets"], sheets=False,
                                         dsp={eq: dict(tab=1, knob="dots", label="EQ de platine", color="#ff8800",
                                                       order=[eq + ".mxVar2", eq + ".mxVar0"])},
                                         large=[eq + ".mxVar1", "mix.balance"],
                                         labels={"mix.volume": "Volume"},
                                         constants=[eq + ".active", "input.dcBlock"]),
                          columnOrder=[3, 2, 1, 0], columnLabels={"0": "A"})
            generate(json.dumps(default() | dict(layout=layout)), out)
            self.assertEqual(hex_field(out, "layoutJsonHex"), layout)
            for bad in [dict(dsp={"mix": dict(tab=1)}), dict(dsp={"multiband": {}}), dict(constants=["eq.body"]),
                        dict(tabs=["A", "A"]), dict(knob="dial"), dict(dsp={eq: dict(tab=2)}),
                        dict(dsp={eq: dict(color="orange")}), dict(dsp={"output.eq": dict(label="EQ")}), dict(labels={"mix.missing": "X"}), dict(sheets="non"),
                        dict(dsp={eq: dict(order=[eq + ".active"])}), dict(dsp={eq: dict(order=["mix.balance"])}),
                        dict(dsp={eq: dict(order=[eq + ".mxVar0"] * 2)}), dict(dsp={"mix": dict(order=["mix.volume"])}),
                        dict(dsp={"mix": dict(order=["mix.mute"])}), dict(dsp={"output.eq": dict(order=["output.eq.eqLow"])}),
                        dict(large=["mix.useSplay"]), dict(large=["mix.volume"]), dict(large=["output.eq.eqLow"]),
                        dict(large=["mix.balance"] * 2), dict(large="mix.balance")]:
                with self.assertRaises(ValueError):
                    generate(json.dumps(default() | dict(layout=dict(interface=bad))), out)
            for bad in [dict(columnOrder=[0, 1]), dict(columnLabels={"4": "X"}), dict(labels={"gain": "Trim"})]:
                with self.assertRaises(ValueError):
                    generate(json.dumps(default() | dict(layout=bad)), out)

    def test_selector_is_embedded_as_presentation_only(self):
        data = default()
        layout = dict(interface=dict(pages={"0": dict(selector=["s0", "s1"])}))
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            generate(json.dumps(data | dict(layout=layout)), out)
            self.assertEqual(hex_field(out, "layoutJsonHex"), layout)
            self.assertEqual(hex_field(out, "graphJsonHex"), data["graph"])
            # A standalone import cannot refer to a block from another tab.
            layout["interface"]["tabs"] = ["Autre"]
            layout["interface"]["blocks"] = {"s1": {"tab": 1}}
            with self.assertRaisesRegex(ValueError, "Sélecteur de tranches"):
                generate(json.dumps(data | dict(layout=layout)), out)

    def test_values_sizes_and_cells(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            data = default()
            eq = next(f for f in families(data["graph"]) if f.startswith("variant."))
            low, high = eq + ".mxVar0", eq + ".mxVar3"
            for lane in data["graph"]["lanes"]:
                for op in lane["ops"]:
                    if op.get("family") == eq:
                        op["args"]["mxVar0"] = -6
            good = dict(constants=[low], values={low: -6}, sizes={high: "wide"}, scale="large", labelSize=16,
                        labelPlace="below", switch="segments", names="id", blocks={"s0": dict(color="#aabbcc"), "o0": dict(label="{nom} {n}")},
                        pages={"0": dict(columns=3, cells={"s0": 4}, spans={"s0": [2, 1]}, rowHeights={"1": 40})},
                        dsp={eq: dict(columns=2, cells={high: 3}, labelSize=20, scale="small", fader="hblade", rowHeights={"0": 60},
                                      columnWidths={"1": 90})})
            # Lane tabs, elements, a shape for one setting and the moments measured.
            good.update(tabs=["Platine", "Sortie"], shapes={high: "needle", "mix.volume": "led"}, probes={"s0": ["op:" + data["graph"]["lanes"][0]["ops"][0]["id"], "end"], "s1": []})
            good["blocks"]["s0"]["tab"] = 1
            good["dsp"][eq].update(elements={"#1": dict(text="Aigus · {tranche}", span=[2, 1], align="center")})
            good["dsp"][eq]["cells"]["#1"] = 6
            good["pages"]["2"] = dict(columns=2, elements={"#1": dict(text="Sorties")}, cells={"#1": 1})
            # A meter and a surface with two axes, in a panel then on a page.
            good["dsp"][eq]["elements"]["#2"] = dict(kind="meter", shape="leds")
            good["dsp"][eq]["elements"]["#3"] = dict(kind="pad", x=high, y="mix.volume", text="Aigus", span=[2, 2])
            good["pages"]["2"]["elements"]["#2"] = dict(kind="meter", lane="s1", at="op:" + data["graph"]["lanes"][1]["ops"][0]["id"], shape="numeric")
            good["pages"]["2"]["elements"]["#3"] = dict(kind="pad", lane="o0", x="output.mix.mixVolume", y="output.mix.mixVolume")
            good["pages"]["2"]["elements"]["#4"] = good["pages"]["2"]["elements"]["#2"] | dict(shape="peak")
            good["pages"]["2"]["elements"]["#5"] = good["pages"]["2"]["elements"]["#2"] | dict(shape="signal")
            good["pages"]["2"]["elements"]["#6"] = good["pages"]["2"]["elements"]["#2"] | dict(shape="clip")
            step = next(i for i, op in enumerate(data["graph"]["lanes"][0]["ops"]) if op.get("family") == eq)
            points = probe_points(data["graph"], dict(interface=good))
            self.assertEqual(points[:4], [(0, 0), (0, step), (1, 0), (1, step)])
            self.assertEqual(len(points), 2 + 2 + 1 + 1)
            # MIDI and OSC engines, and what differs from the generated map.
            first = data["graph"]["lanes"][0]
            mix = next(op["id"] for op in first["ops"] if op.get("family") == "mix")
            link = dict(type="cc", channel=2, number=20, mode="relative")
            good["control"] = dict(engines=["midi", "osc"], device=True, port=9000, reply=dict(host="192.168.1.20", port=9001), map={
                f"{mix}:volume": dict(midi=link, osc="/table/1/niveau"), f"{first['id']}:@mute": dict(midi=None, osc="")})
            for control in [dict(engines=["midi", "midi"]), dict(engines=["dmx"]), dict(engines=["osc"], device=True),
                            dict(engines=["midi"], device=1), dict(port=80), dict(reply=dict(host="a b", port=1)),
                            dict(map={"gone:volume": dict(osc="/a")}), dict(map={f"{mix}:volume": dict(osc="/mx/quit")}),
                            dict(map={f"{mix}:volume": dict(osc="volume")}),
                            dict(map={f"{mix}:volume": dict(midi=link | dict(channel=17))}),
                            dict(map={f"{mix}:volume": dict(midi=link | dict(type="note"))})]:
                with self.subTest(control=control), self.assertRaises(ValueError):
                    generate(json.dumps(data | dict(layout=dict(interface=good | dict(control=control)))), out)
            for knob in ("classic", "blade", "machined", "halo", "slider", "column"):
                layout = dict(interface=good | dict(knob=knob))
                generate(json.dumps(data | dict(layout=layout)), out)
                self.assertEqual(hex_field(out, "layoutJsonHex"), layout)
            for bad in [dict(values={low: -3}), dict(constants=[]), dict(values={low: "x"}), dict(sizes={high: "giant"}),
                        dict(large=[high]), dict(sizes={"mix.volume": "wide"}), dict(scale="giant"), dict(labelSize=8),
                        dict(labelSize=True), dict(dsp={eq: dict(columns=9)}), dict(dsp={eq: dict(cells={"mix.balance": 0})}),
                        dict(dsp={eq: dict(cells={high: 256})}), dict(dsp={"output.eq": dict(columns=2)}),
                        dict(dsp={eq: dict(rowHeights={"0": 4})}), dict(switch="round"), dict(names="long"),
                        dict(blocks={"s99": dict(color="#ffffff")}), dict(blocks={"s0": dict(label="A")}),
                        dict(pages={"3": dict(columns=2)}), dict(pages={"0": dict(cells={"s99": 1})}),
                        dict(pages={"0": dict(columns=1, spans={"s0": [2, 1]})}),
                        dict(shapes={high: "led"}), dict(shapes={"output.eq.eqLow": "needle"}), dict(shapes={eq + ".missing": "needle"}),
                        dict(probes={"s99": ["end"]}), dict(probes={"s0": ["op:absent"]}), dict(probes={"s0": ["end", "end"]}), dict(probes={"s0": [0]}),
                        dict(blocks={"s0": dict(tab=3)}), dict(blocks={"s0": dict(tab=True)}),
                        dict(pages={"1": dict(columns=1, elements={"#1": dict(text="A", span=[2, 1])})}),
                        dict(pages={"1": dict(elements={"#1": dict(text=" ")})}), dict(pages={"1": dict(cells={"#2": 1})}),
                        dict(pages={"1": dict(elements={"1": dict(text="A")})}),
                        dict(dsp={"output.eq": dict(elements={"#1": dict(text="A")})}),
                        *(dict(pages={"0": dict(elements={"#1": bad})}) for bad in (
                            dict(kind="meter"), dict(kind="meter", lane="s99"), dict(kind="meter", lane="s0", at="op:absent"),
                            dict(kind="meter", lane="s0", shape="round"), dict(kind="pad", lane="s0", x="mix.volume"),
                            dict(kind="pad", lane="s0", x="mix.volume", y="mix.mute"),
                            dict(kind="pad", lane="s0", x="mix.volume", y="output.mix.mixVolume"), dict(kind="clock", lane="s0"))),
                        dict(dsp={eq: dict(elements={"#1": dict(kind="meter", lane="s0")})}),
                        dict(dsp={"output.eq": dict(labelSize=14)})]:
                with self.assertRaises(ValueError, msg=str(bad)):
                    generate(json.dumps(data | dict(layout=dict(interface=good | bad))), out)

    def test_linked_controls_export_exact_operation(self):
        data = default()
        lane = data["graph"]["lanes"][0]
        op = next(op for op in lane["ops"] if op.get("family") == "mix")
        linked = dict(kind="control", render="fader", shape="marker", lane="s0",
                      op=op["id"], control="mix.volume")
        lane["busCount"] = 2
        sum_index = len(lane["ops"])
        lane["ops"].append(dict(id="sum", kind="laneSum", bus=0, left=1, right=2,
                                args=dict(leftGain=1, rightGain=.5)))
        lane["bands"] = [dict(id="dry-branch", name="Sec", bus=1, gain=dict(op=sum_index, control="leftGain")),
                         dict(id="wet-branch", name="Traité", bus=2, gain=dict(op=sum_index, control="rightGain"))]
        branch = linked | dict(op="dry-branch", control="band.level")
        effect = next(op for op in lane["ops"] if op.get("inserted"))
        active = dict(kind="control", render="switch", shape="power", lane="s0",
                      op=effect["id"], control=effect["family"] + ".active")
        input_op = next(op for op in lane["ops"] if op.get("family") == "input")
        dc = dict(kind="control", render="switch", lane="s0", op=input_op["id"], control="input.dcBlock")
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            for element, valid in ((linked, True), (linked | dict(op="missing"), False),
                                   (linked | dict(control="mix.mute"), False),
                                   (linked | dict(shape="center"), False), (branch, True),
                                   (branch | dict(op="wet-branch"), True),
                                   (branch | dict(op="sum"), False),
                                   (branch | dict(op="missing-branch"), False),
                                   (active, True), (dc, True), (dc | dict(control="input.gain"), False), (active | dict(op=op["id"]), False),
                                   (active | dict(shape="marker"), False),
                                   (branch | dict(render="switch", shape="power"), False)):
                layout = dict(interface=dict(pages={"0": dict(elements={"#1": element})}))
                payload = json.dumps(data | dict(layout=layout))
                if valid:
                    generate(payload, out)
                    self.assertEqual(hex_field(out, "layoutJsonHex"), layout)
                else:
                    with self.assertRaises(ValueError):
                        generate(payload, out)

    def test_values_read_by_the_executor(self):
        """Mutes, bypass, Cue sends: announced by the layout, they must be the ones of the graph."""
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            data = default()
            eq = next(f for f in families(data["graph"]) if f.startswith("variant."))
            held = dict(stored_values(data["graph"]))
            for key in ("output.mix.mute", "mix.mute", "mix.cue", eq + ".active"):
                layout = lambda value: dict(interface=dict(constants=[key], values={key: value}))
                generate(json.dumps(data | dict(layout=layout(held[key]))), out)
                with self.assertRaises(ValueError, msg=key):
                    generate(json.dumps(data | dict(layout=layout(1 - held[key]))), out)
            band = dict(id="s", kind="source", ops=[dict(kind="laneSum", args=dict(leftGain=.5))], destinations=[],
                        bands=[dict(gain=dict(op=0, control="leftGain"))])
            self.assertEqual(dict(stored_values(dict(lanes=[band]))), {"band.level": .5})

    def test_custom_icon(self):
        with tempfile.TemporaryDirectory() as tmp, chdir(tmp), patch("version.subprocess.run"), patch.dict(
            os.environ, GITHUB_RUN_NUMBER="42", GITHUB_RUN_ATTEMPT="1", GITHUB_SHA="a"*40,
            GITHUB_RUN_ID="123", GITHUB_OUTPUT="outputs"
        ):
            out = Path(".")
            icon = base64.b64encode(ICON.read_bytes()).decode("ascii")
            generate(json.dumps(default() | dict(icon=icon)), out)
            self.assertEqual((out / "portable.ico").read_bytes(), ICON.read_bytes())
            stamp(out)
            self.assertIn('1 ICON "portable.ico"', Path("version.rc").read_text())
            for bad in ["not base64", base64.b64encode(b"\0\0\2\0\0\0").decode()]:
                with self.assertRaises(ValueError):
                    generate(json.dumps(default() | dict(icon=bad)), out)

    def test_tables_of_the_default_graph(self):
        graph = default()["graph"]
        t = build_tables(graph, controls_of(graph))
        self.assertEqual(t["inputCount"], 8)
        self.assertEqual(t["outputs"], 4)
        self.assertEqual([p[:3] for p in t["ports"]], [(0, 2, 1), (1, 2, 3), (2, 2, 5), (3, 2, 7), (4, 2, 1), (5, 2, 3)])
        self.assertEqual(len(set(t["keys"])), len(t["keys"]))
        self.assertIn("lane-src-1:send1:mute", t["keys"])
        # The Cue send of each deck starts muted, as in the model.
        self.assertEqual(t["values"][t["keys"].index("lane-src-1:send1:mute")][1], 1.0)

    def test_bands_on_their_own_pair(self):
        tap = lambda bus, left, pair, **more: dict(kind="laneTap", bus=bus, left=left, args=dict(pairIndex=pair, **more))
        step = lambda bus, index=0, kind="lpLPF": {"kind": kind, "bus": bus, "def": index, "args": {}}

        def lane(*bands, last=1, formula="BLowPass.ar(dry, hz.clip(20, 20000), 1.4e0)"):
            ops = [dict(kind="input", bus=0), tap(0, 1, 1), tap(0, 2, 2), *bands, dict(kind="laneSum", bus=0, left=1, right=2)]
            ops += [tap(0, 0, last)] if last is not None else []
            return dict(defs=[dict(name="mx_variant_a_b_8", width=8, variant=dict(formula=formula, controls=[dict(name="hz")])), dict(name="mx_mix_8", width=8)],
                        lanes=[dict(width=8, ops=ops + [step(0, 1, "mix")])])

        result = narrow(lane(step(1), dict(kind="laneMeter", bus=1), step(2)))
        self.assertEqual([(d["name"], d["width"]) for d in result["defs"]], [("mx_mix_8", 8), ("mx_variant_a_b_2", 2)])
        self.assertEqual([op["def"] for op in result["lanes"][0]["ops"] if "def" in op], [1, 1, 0])
        file_graph=lane(step(1),step(2))
        file_graph["defs"] += [dict(name="scmixer.file-player.8",width=8),dict(name="scmixer.file-preparation",width=1)]
        file_graph["lanes"][0]["ops"].insert(0,dict(kind="laneFile",bus=0,**{"def":2}))
        pruned=narrow(file_graph)
        self.assertIn("scmixer.file-preparation",[d["name"] for d in pruned["defs"]])
        for op in pruned["lanes"][0]["ops"]:
            if op["kind"]=="laneFile":self.assertEqual(pruned["defs"][op["def"]]["name"],"scmixer.file-player.8")
        # Every channel of the sum is heard, or a band carries them all: nothing changes.
        for graph in (lane(step(1), step(2), last=None), lane(step(1), step(2), last=0), lane(step(1), step(2), last=-1)):
            before = copy.deepcopy(graph)
            self.assertEqual(narrow(graph), before)
        # Phases spread over the channels, or their mean: a step on two channels would sound otherwise.
        for formula in ("SinOsc.ar(hz, (0..input.asArray.size - 1)) * dry", "dry - Mix.ar(dry)", "dry.size * dry", "dry[0] * hz"):
            graph = lane(step(1), step(2), formula=formula)
            before = copy.deepcopy(graph)
            self.assertEqual(narrow(graph), before)
        # A channel-wise step, then a mean of the channels it leaves: both keep their width. The other band does not wait.
        mixed = lane(step(1), step(1, 2), step(2))
        mixed["defs"].append(dict(name="mx_variant_w_8", width=8, variant=dict(formula="dry.asArray.mean")))
        self.assertEqual([(op["bus"], mixed["defs"][op["def"]]["width"]) for op in narrow(mixed)["lanes"][0]["ops"] if "def" in op],
                         [(1, 8), (1, 8), (2, 2), (0, 8)])
        whole = lane(step(1))
        whole["lanes"][0]["ops"][1]["args"]["pairIndex"] = 0
        before = copy.deepcopy(whole)
        self.assertEqual(narrow(whole), before)

    def test_functions_once_per_block(self):
        code = '''void compute() {
		for (int i0 = 0; i0 < count; i0 = i0 + 1) {
			int iTemp0 = iRec1[1] % 64;
			int iTemp1 = iTemp0 == 0;
			float fElse24 = fmaf(3e+01f, std::pow(666.6667f, fRec19[0]), 0.0f);
			fRec18[0] = ((iTemp1) ? fElse24 : fRec18[1]);
			float fHeard = std::pow(2.0f, fRec19[0]);
			output0[i0] = fHeard;
			float fTwice = std::exp(fRec19[0]);
			fRec20[0] = ((iTemp1) ? fTwice : fRec20[1]);
			fRec21[0] = fTwice;
		}'''
        lean = once_per_block(code)
        self.assertIn("float fElse24 = ((iTemp1) ? fmaf(3e+01f, std::pow(666.6667f, fRec19[0]), 0.0f) : 0.0f);", lean)
        self.assertEqual(sum(a != b for a, b in zip(code.split("\n"), lean.split("\n"))), 1)

    def test_plan_of_supercollider(self):
        graph = json.loads(DEFAULT_MODEL.read_text(encoding="utf-8"))["graph"]
        graph["defs"][0]["fixed"] = dict(windowSize=0.2)
        controls = [dict(freq=1.0) for _ in graph["defs"]]
        with tempfile.TemporaryDirectory() as folder:
            plan = Path(folder) / "plan.scd"
            tables = write_plan(graph, controls, plan, [(0, 1)])
            text = plan.read_text(encoding="utf-8")
        self.assertEqual(text.count("'source',"), 4)
        # Same indices as GraphData.h: the console and the player name a value by its rank.
        self.assertEqual(text.split("controls: #[")[1].split("]")[0].count(",") + 1, len(tables["keys"]))
        self.assertIn("['windowSize',0.2]", text)

    def test_source_read_from_a_file(self):
        data = default()
        data["graph"]["lanes"][0].update(inputs=[], file=dict(loop=True))
        with tempfile.TemporaryDirectory() as folder:
            generate(json.dumps(data), Path(folder))
            plan = Path(folder) / "plan.scd"
            tables = write_plan(data["graph"], [{} for _ in data["graph"]["defs"]], plan)
            lanes = plan.read_text(encoding="utf-8").split("lanes: #[")[1]
        # No port nor channel: the next source takes the first ones.
        self.assertEqual((tables["inputs"][:4], tables["inputCount"]), ([-1, -1, 0, 1], 6))
        self.assertEqual([lane for lane, _, _, is_input in tables["ports"] if is_input], [1, 2, 3])
        self.assertEqual(re.findall(r"'source',\d+,\d+,\d+,(-?\d+),", "[" + lanes), ["-1", "0", "2", "4"])

    def test_routing_through_a_bus(self):
        graph = copy.deepcopy(default()["graph"])
        lanes = graph["lanes"]
        bus = dict(id="lane-bus", name="Bus", kind="bus", width=2, busCount=0, ops=[],
                   destinations=[dict(lane="lane-master", levelDb=0, mute=False,
                                      channelMap=[dict(**{"from": 1, "to": 1}), dict(**{"from": 2, "to": 2})])])
        lanes.insert(4, bus)
        lanes[0]["destinations"].append(dict(lane="lane-bus", levelDb=-6, mute=False,
                                             channelMap=[dict(**{"from": 1, "to": 2})]))
        graph["order"] = ["lane-src-1", "lane-src-2", "lane-src-3", "lane-src-4", "lane-bus", "lane-master",
                          "lane-cue"]
        t = build_tables(graph, controls_of(graph))
        self.assertEqual(t["maps"], [(0, 1), (0, 0), (1, 1)])
        sends = [s for s in t["sends"] if s[0] == 4]
        self.assertEqual(len(sends), 1)
        self.assertAlmostEqual(t["values"][sends[0][3]][1], 10 ** (-6 / 20))
        bad = copy.deepcopy(graph)
        bad["lanes"][0]["destinations"][-1]["channelMap"] = [dict(**{"from": 3, "to": 1})]
        with self.assertRaises(ValueError):
            build_tables(bad, controls_of(bad))


if __name__ == "__main__":
    unittest.main()
