"""Write a synthetic Mixxx layout in the TouchOSC format for rendering tests."""
import sys
import uuid
import zlib
import xml.etree.ElementTree as ET
from pathlib import Path


def control(parent, kind, name, frame, tint, text="", value=0):
    node_id = uuid.uuid5(uuid.NAMESPACE_URL, f"https://scmixer.local/fixture/{name}")
    node = ET.SubElement(parent, "node", {"ID": str(node_id), "type": kind})
    properties = ET.SubElement(node, "properties")

    def prop(key, data):
        entry = ET.SubElement(properties, "property")
        ET.SubElement(entry, "key").text = key
        element = ET.SubElement(entry, "value")
        if isinstance(data, dict):
            for field, magnitude in data.items():
                ET.SubElement(element, field).text = str(magnitude)
        else:
            element.text = str(data)

    def rgb(hex_color):
        return dict(zip("rgba", [int(hex_color[i:i + 2], 16) / 255 for i in (0, 2, 4)] + [1]))

    prop("name", name)
    prop("frame", dict(zip(("x", "y", "w", "h"), frame)))
    prop("color", rgb(tint))
    prop("textColor", rgb("e7eef6"))
    prop("visible", 1)
    prop("background", int(kind != "LABEL"))
    prop("outline", 0)
    prop("orientation", 0)
    prop("buttonType", int(kind == "BUTTON"))
    prop("textSize", 15 if name != "title" else 23)
    values = ET.SubElement(node, "values")
    for key, default in (("x", value), ("text", text)):
        entry = ET.SubElement(values, "value")
        ET.SubElement(entry, "key").text = key
        ET.SubElement(entry, "default").text = str(default)
    return ET.SubElement(node, "children")


document = ET.Element("lexml", {"version": "5"})
root = control(document, "GROUP", "window", (0, 0, 840, 515), "11171e")
control(root, "LABEL", "title", (24, 16, 792, 34), "11171e", "Mixxx · 4 entrées stéréo")
control(root, "LABEL", "subtitle", (24, 54, 792, 25), "11171e", "Maquette TouchOSC · Commandes de test")

for i, title in enumerate(("Platine 1", "Platine 2", "Platine 3", "Platine 4", "Master", "Cue")):
    is_deck = i < 4
    prefix = f"deck{i + 1}" if is_deck else title.lower()
    tint = ("66c7d4", "78bfe9", "87d4b8", "a9b5ef", "72d0ae", "edb992")[i]
    strip = control(root, "GROUP", prefix, (24 + i * 134, 101, 122, 392), "1c2630")
    control(strip, "LABEL", prefix + "-title", (8, 10, 106, 28), tint, title)
    channel = f"Entrée {2*i+1}–{2*i+2}" if is_deck else ("Sortie 1–2" if i == 4 else "Sortie 3–4")
    control(strip, "LABEL", prefix + "-pair", (8, 41, 106, 22), tint, channel)
    control(strip, "BOX", prefix + "-probe-bg", (12, 326, 98, 39), "11171e")
    control(strip, "LABEL", prefix + "-probe", (12, 326, 98, 39), tint, "Sonde L / R")
    if is_deck:
        control(strip, "RADIAL", prefix + "-eq", (27, 73, 68, 68), tint, value=0.5)
        control(strip, "LABEL", prefix + "-eq-label", (12, 146, 98, 24), tint, "EQ")
        control(strip, "BUTTON", prefix + "-cue", (68, 228, 41, 30), tint, "Cue")
    control(strip, "FADER", prefix + "-fader", (24 if is_deck else 43, 186, 36, 124), tint, value=0.72)

Path(sys.argv[1]).write_bytes(zlib.compress(ET.tostring(document, encoding="utf-8")))
