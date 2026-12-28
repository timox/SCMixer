"""Bind only the SC-VST direct host ABI to FaustCollision's input/control ABI."""
from dataclasses import replace

TRANSPORT_SPECS = {
    "hostBpm": dict(min=0, max=1000, default=0, warp="lin"),
    "hostPhase": dict(min=0, max=1, default=0, warp="lin"),
    "hostPositioned": dict(min=0, max=1, default=0, warp="lin"),
}



def bind_direct(definition, scsyndef, macro_specs, *, with_transport=True):
    """Translate bus reads, not effects; reject unfamiliar graph topology."""
    transport = TRANSPORT_SPECS if with_transport else {}
    Const, Ref, UGen = scsyndef.Const, scsyndef.Ref, scsyndef.UGen
    if definition.params or definition.param_names or definition.variants:
        raise ValueError("Unexpected controls in SC-VST direct SynthDef")
    if len(macro_specs) != 16 or set(macro_specs) & set(TRANSPORT_SPECS):
        raise ValueError("Expected sixteen distinct physical macro slots")
    expected = {("ar", 2): 2, ("kr", 0): 16}
    if with_transport:
        expected[("kr", 16)] = len(transport)
    seen = set()
    ugens = [UGen(0, "NumOutputBuses", "ir", 0, [], ["ir"])]
    params, param_names = [], {}
    for u in definition.ugens:
        index = u.index + 1
        inputs = [Ref(i.ugen + 1, i.output) if isinstance(i, Ref) else i for i in u.inputs]
        if u.cls == "In":
            if len(inputs) != 1 or not isinstance(inputs[0], Const):
                raise ValueError("Computed bus is not part of the direct host ABI")
            key = (u.rate, inputs[0].value)
            if key not in expected or key in seen or u.output_rates != [u.rate] * expected[key]:
                raise ValueError(f"Unexpected direct host bus: {key}")
            seen.add(key)
            if key == ("ar", 2):
                ugens.append(replace(u, index=index, inputs=[Ref(0, 0)]))
            else:
                specs = macro_specs if key == ("kr", 0) else transport
                start = len(params)
                for name, spec in specs.items():
                    param_names[len(params)] = name
                    params.append(spec["default"])
                ugens.append(UGen(index, "Control", "kr", start, [], u.output_rates))
        else:
            ugens.append(replace(u, index=index, inputs=inputs))
    if seen != set(expected):
        raise ValueError(f"Missing direct host buses: {set(expected) - seen}")
    return replace(definition, ugens=ugens, params=params, param_names=param_names), {
        "specs": {**macro_specs, **transport}
    }
