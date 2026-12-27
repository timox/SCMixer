"""Validate compiled Faust JSON against the authoritative physical-control descriptor."""
import math


def verify_faust_ui(info, inputs, outputs, specs):
    """Check the compiled descriptor against the translator's physical-control contract."""
    if (info["inputs"], info["outputs"]) != (inputs, outputs):
        raise ValueError("Faust compiler reported incompatible I/O")

    def sliders(items):
        for item in items:
            if "items" in item:
                yield from sliders(item["items"])
            elif item["type"] == "hslider":
                yield item
            else:
                raise ValueError(f"Unexpected Faust UI element: {item['type']}")

    controls = list(sliders(info["ui"]))
    if len(controls) != len(specs) or {c["label"] for c in controls} != set(specs):
        raise ValueError("Faust UI controls differ from the translated physical slots")
    for item in controls:
        spec = specs[item["label"]]
        for descriptor, upstream in (("min", "min"), ("max", "max"), ("init", "default")):
            # Faust's JSON prints decimal values at limited precision.
            if not math.isclose(item[descriptor], spec[upstream], rel_tol=1e-6, abs_tol=1e-7):
                raise ValueError(f"Faust UI differs for {item['label']}/{descriptor}")

        for field in ("address", "step"):
            if field in spec and (item[field] != spec[field] if field == "address" else not math.isclose(
                    item[field], spec[field], rel_tol=1e-6, abs_tol=1e-7)):
                raise ValueError(f"Faust UI differs for {item['label']}/{field}")
