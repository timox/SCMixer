.pragma library

function sharedExcerpt(rows, selected, info) {
    const ranges = info?.sourceRanges || []
    const last = ranges[ranges.length - 1]
    return !!last && rows.some(row => row.key !== selected?.key &&
        [row.descriptor.implementation, ...(row.descriptor.synthDefs || [])].some(model => {
            const entries = model?.sourceRanges || []
            const region = entries[entries.length - 1]
            return region && region.file === last.file && region.from === last.from && region.to === last.to
        }))
}

function categoryLabel(category) {
    return ({Filters: "Filtres", Saturation: "Saturation", Dynamics: "Dynamique",
             Modulation: "Modulation", "Lo-fi": "Lo-fi", Space: "Espace"})[category] || category || ""
}

function sectionName(category) {
    return category ? "SC-DSP · " + categoryLabel(category) : ""
}

function personalDescriptor(entry, effect, nativeStage = null) {
    const doc = entry.documentation || (effect?.code === entry.formula ? effect : null)
    const controls = {}
    for (const p of entry.controls || [])
        controls[p.name] = p.min + " – " + p.max + " · défaut " + p["default"]
    const model = nativeStage?.synthDefs?.find(m => m.id === entry.model)
    const fields = effect ? [] : (nativeStage?.fields || []).filter(f => model?.gui?.includes(f.key))
    return {label: entry.name, fields, variants:true, personalId:entry.id, effect:effect,
            implementation:{id:entry.id, name:entry.name, synthDef:entry.def, def:entry.def,
                            summary:entry.note, code:entry.formula, controls:controls,
                            parameters:entry.controls || [], functions:doc?.functions || [], calls:doc?.calls || []}}
}

function rows(parameters, query, personal = []) {
    const search = query.trim().toLocaleLowerCase()
    const result = []
    for (const section of parameters.sections || []) {
        const stages = section.path.reduce((value, key) => value?.[key], parameters)
        for (const key of Object.keys(stages || {})) {
            const descriptor = stages[key]
            if (!descriptor.fields) continue
            const implementations = [descriptor.implementation, ...(descriptor.synthDefs || [])].filter(Boolean)
            const keywords = [key, section.label, descriptor.label]
            for (const f of descriptor.fields) keywords.push(f.key, f.label)
            for (const i of implementations) {
                keywords.push(i.name, i.synthDef)
                for (const f of i.functions || []) keywords.push(f.name)
            }
            if (search && !keywords.some(term => String(term || "").toLocaleLowerCase().includes(search))) continue
            result.push({section: section.label, scope: section.scope, stage: section.path.slice(1).concat(key).join('/'),
                         key: section.path.concat(key).join("."), descriptor: descriptor})
        }
    }
    const effects = Object.values(parameters?.source?.lp?.scDsp || {})
    const extra = []
    for (const effect of effects) {
        const words = [effect.label, categoryLabel(effect.category), effect.category, effect.id, ...effect.parameters.map(p => p.name),
                       ...effect.calls.map(c => c.name)]
        if (search && !words.some(word => word.toLocaleLowerCase().includes(search))) continue
        extra.push({section: effect.engine === "faust" ? "Faust · " + categoryLabel(effect.category) : sectionName(effect.category) || "SC-DSP", scope: "lane", stage: effect.id, key: "sc-dsp." + effect.id,
                     descriptor: effectDescriptor(effect)})
    }
    for (const entry of personal) {
        if (!entry.published || entry.native) continue
        const effect = effects.find(e => e.variantId && e.variantId === entry.originEffectId)
        const section = sectionName(effect?.category) || (entry.scope === "source" ? "Mes DSP · Filtres" : "Mes DSP · Dynamique")
        const words = [entry.name, section, entry.note, entry.model, ...(entry.documentation?.calls || []).map(c => c.name), ...(entry.controls || []).map(p => p.name)]
        if (search && !words.some(word => (word || "").toLocaleLowerCase().includes(search))) continue
        extra.push({section, scope:entry.scope, stage:entry.stage, key:"variant." + entry.id,
                    descriptor:personalDescriptor(entry, effect, parameters?.[entry.scope]?.[entry.stage])})
    }
    return result.concat(extra.sort((a,b) => a.section.localeCompare(b.section)))
}

// The host envelope owns routing and bypass. Do not expose unrelated filter controls.
function effectDescriptor(effect) {
    return {label: effect.label, fields: [], implementation: effect, effect: effect, variants: !!effect.variantId && effect.engine !== "faust"}
}

function stepDescriptor(parameters, laneKind, step) {
        if (step?.type === "faust") {
            const effect = parameters?.source?.lp?.scDsp?.[step.effect];
            if (!effect) return;
            return Object.assign(effectDescriptor(effect), {
                fields: (effect.parameters || []).map(p => Object.assign({}, p, {
                    key: p.name, label: p.name, type: "number", description: p.help || ""
                }))
            });
        }
        if (step?.stage === "laneTone") return parameters?.internalSynthDefs?.["mx_laneTone_{width}"];
        if (step?.stage === "laneFile") return parameters?.internalSynthDefs?.["mx_laneFile_{width}"];
        if (step?.stage === "laneRecord") return parameters?.internalSynthDefs?.["mx_laneRecord_{width}"];
        if (step?.stage === "laneClip")
            return parameters?.internalSynthDefs?.[step.settings?.oversample ? "mx_laneClip2x_{width}" : "mx_laneClip_{width}"];
        const base = parameters?.[step?.custom ? step.scope || "source" : laneKind]?.[step?.stage];
        const effect = base?.scDsp?.[step?.variant?.def];
        if (effect) return effectDescriptor(effect);
        if (step?.variant?.originEffectId) {
            const origin = Object.values(base?.scDsp || {}).find(e => e.variantId === step.variant.originEffectId);
            return personalDescriptor(step.variant, origin);
        }
        return base;
    }
