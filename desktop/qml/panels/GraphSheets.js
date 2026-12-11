.pragma library

// All matching stage descriptors are retained when one physical Synth contains multiple stages.
function matchingSheets(parameters, scope, synthDef, width, variants) {
    if (!parameters || !synthDef) return [];
    const result = [];
    function exact(pattern) {
        return !!pattern && pattern.replace("{width}", String(width)) === synthDef;
    }
    function visit(entries, parent, internal) {
        for (const [key, descriptor] of Object.entries(entries || {})) {
            const path = parent ? parent + "/" + key : key;
            if (descriptor.implementation || descriptor.synthDefs) {
                const variant = !internal && variants?.[key];
                const copy = variant && exact(variant.def) ? variant : null;
                const model = (descriptor.synthDefs || []).find(m => copy ? m.id === copy.model : exact(m.def));
                if (exact(descriptor.implementation?.synthDef) || model)
                    result.push({ descriptor, path, internal, model: model?.id || "", variant: copy });
            } else if (!internal && typeof descriptor === "object" && descriptor !== null) {
                visit(descriptor, path, false);
            }
        }
    }
    visit(parameters[scope], "", false);
    visit(parameters.internalSynthDefs, "", true);
    return result;
}
