"""Compile the supported visual subset of a modern TouchOSC document."""
import json
import sys
import xml.etree.ElementTree as ET
import zlib
from pathlib import Path

SUPPORTED = {"GROUP", "BOX", "LABEL", "TEXT", "FADER", "RADIAL", "BUTTON"}
warnings = set()


def read_node(node):
    kind = node.attrib["type"]
    props = {p.findtext("key"): p.find("value") for p in node.findall("properties/property")}
    name = props["name"].text or node.attrib["ID"]
    if kind not in SUPPORTED:
        warnings.add(f"{name}: {kind}")
        return None
    if props.get("script") is not None and props["script"].text:
        warnings.add(f"{name}: Lua")
    if node.find("messages") is not None:
        warnings.add(f"{name}: messages OSC/MIDI")
    frame = [int(round(float(props["frame"].findtext(k)))) for k in ("x", "y", "w", "h")]
    if frame[2] <= 0 or frame[3] <= 0:
        raise ValueError(f"{name}: invalid dimensions {frame}")
    values = {v.findtext("key"): v.findtext("default") for v in node.findall("values/value")}
    return {
        "type": kind, "name": name, "id": node.attrib["ID"],
        "frame": frame, "visible": props["visible"].text == "1",
        "color": [float(props["color"].findtext(k)) for k in ("r", "g", "b", "a")],
        "foreground": [float(props["textColor"].findtext(k)) for k in ("r", "g", "b", "a")]
        if "textColor" in props else [1, 1, 1, 1],
        "background": props["background"].text == "1",
        "outline": "outline" in props and props["outline"].text == "1",
        "horizontal": "orientation" in props and props["orientation"].text == "1",
        "toggle": "buttonType" in props and props["buttonType"].text == "1",
        "text": values.get("text") or "", "value": float(values.get("x") or 0),
        "fontSize": int(float(props["textSize"].text)) if "textSize" in props else 14,
        "children": [
            item for child in node.findall("children/node") if (item := read_node(child)) is not None
        ],
    }


def main():
    source, target = map(Path, sys.argv[1:])
    document = ET.fromstring(zlib.decompress(source.read_bytes()))
    if document.tag != "lexml" or document.get("version") not in {"3", "4", "5"}:
        raise ValueError("TouchOSC document version unsupported")
    root = read_node(document.find("node"))
    target.write_text(json.dumps({"root": root, "warnings": sorted(warnings)}), encoding="utf-8")
    print(f"{source.name} -> {target.name} ({len(warnings)} warnings)")
    for warning in sorted(warnings):
        print(f"  {warning}")


if __name__ == "__main__":
    main()
