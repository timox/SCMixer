"""Validate compiled Faust JSON against the authoritative physical-control descriptor."""
import math


def sliders(items, resources=(), observations=()):
    for item in items:
        if "items" in item:
            yield from sliders(item["items"], resources, observations)
        elif item["type"] == "hslider":
            yield item
        elif item["type"] == "soundfile" and item["label"] in resources:
            resources.remove(item["label"])
        elif item["type"] == "hbargraph" and item["label"] in observations:
            spec = observations.pop(item["label"])
            if item["min"] != spec["min"] or not math.isclose(item["max"], spec["max"], rel_tol=1e-6):
                raise ValueError("Unexpected Faust observation range")
        else:
            raise ValueError(f"Unexpected Faust UI element: {item['type']}")


def verify_faust_ui(info, inputs, outputs, specs, *, resources=(), observations=()):
    """Check the compiled descriptor against the translator's physical-control contract."""
    if (info["inputs"], info["outputs"]) != (inputs, outputs):
        raise ValueError("Faust compiler reported incompatible I/O")

    resource_names = {r["id"] for r in resources}
    observation_specs = {r["id"]: r for r in observations}
    controls = list(sliders(info["ui"], resource_names, observation_specs))
    if resource_names or observation_specs:
        raise ValueError("Faust UI resource or observation missing")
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
