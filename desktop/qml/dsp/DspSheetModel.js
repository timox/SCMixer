.pragma library

function implementation(descriptors, value) {
    const choices = descriptors.synthDefs || []
    return descriptors.implementation || choices.find(entry => entry.id === value.model)
            || (choices.length === 1 ? choices[0] : null)
}
function graphName(info, variant, width) {
    const pattern = variant?.def || info?.synthDef || info?.def || ""
    return pattern.includes("{width}") ? (width ? pattern.replace("{width}", String(width)) : "") : pattern
}
function stageRef(target, stage, info, def) {
    return {scope: target?.scope || "", target: target?.targetId || "", stage: stage,
            model: info?.id || info?.name || "", def: def}
}
function linkedDocs(calls, docs) {
    const result = docs.filter(entry => entry.url)
    for (const call of calls) {
        if (call.doc && !result.some(link => link.name === call.doc))
            result.push({name: call.doc, url: "https://doc.sccode.org/Classes/" + call.doc + ".html"})
    }
    return result
}
function atWidth(entries, width) {
    return (entries || []).filter(entry => !entry.width || (entry.width === "mono" && width === 1)
            || (entry.width === "stereoOrMore" && width >= 2) || (entry.width === "multichannel" && width > 2))
}

function controlLabels(groups, fields, className, argument) {
    const keys = []
    for (const group of groups) {
        if (!group.name.startsWith(className + ".")) continue
        for (const param of group.parameters) {
            if (param.name !== argument) continue
            for (const key of param.controls) if (!keys.includes(key)) keys.push(key)
        }
    }
    return keys.map(key => fields.find(field => field.key === key)?.label || key)
}

function initialVariant(entries, applied, model) {
    return entries.find(entry => applied && entry.id === applied.id)
            || entries.find(entry => entry.native && entry.model === model) || entries[0]
}

// Le catalogue concatène les régions communes puis celle de l'étage avec une ligne vide.
function sourceExcerpt(info) {
    const code = info?.code || ""
    const ranges = info?.sourceRanges || []
    const lines = code.split(/\r?\n/)
    const expected = ranges.reduce((n, range) => n + range.to - range.from + 1, ranges.length - 1)
    if (!ranges.length || expected !== lines.length) return {code: code, firstLine: 1, range: null}
    const range = ranges[ranges.length - 1]
    return {code: lines.slice(-(range.to - range.from + 1)).join("\n"), firstLine: range.from, range: range}
}

function sourceNumbers(info) {
    const numbers = []
    for (const range of info?.sourceRanges || []) {
        if (numbers.length) numbers.push(0)
        for (let n = range.from; n <= range.to; ++n) numbers.push(n)
    }
    return numbers.length === (info?.code || "").split(/\r?\n/).length ? numbers : []
}
