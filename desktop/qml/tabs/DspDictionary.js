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

function rows(parameters, query) {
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
    for (const effect of Object.values(parameters?.source?.lp?.scDsp || {})) {
        const words = [effect.label, effect.category, effect.id, ...effect.parameters.map(p => p.name),
                       ...effect.calls.map(c => c.name)]
        if (search && !words.some(word => word.toLocaleLowerCase().includes(search))) continue
        result.push({section: "SC-DSP", scope: "lane", stage: effect.id, key: "sc-dsp." + effect.id,
                     descriptor: effectDescriptor(effect)})
    }
    return result
}

// The host envelope owns routing and bypass. Do not expose unrelated filter controls.
function effectDescriptor(effect) {
    return {label: effect.label, fields: [], implementation: effect}
}
