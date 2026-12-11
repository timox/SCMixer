.pragma library

function operations(document) {
    const rows = []
    for (const [path, entry] of Object.entries(document.paths || {})) {
        for (const [verb, operation] of Object.entries(entry)) {
            if (!["get","put","post","patch","delete","head","options","trace"].includes(verb)) continue
            const parameters = new Map()
            for (const param of [...(entry.parameters || []), ...(operation.parameters || [])])
                parameters.set(param.$ref || param.in + ":" + param.name, param)
            rows.push({method: verb.toUpperCase(), path: path, summary: operation.summary || "",
                       tags: operation.tags || [], parameters: [...parameters.values()], operation: operation})
        }
    }
    return rows.sort((a,b) => a.path.localeCompare(b.path) || a.method.localeCompare(b.method))
}

function groups(operations, query) {
    const search = query.trim().toLocaleLowerCase()
    const result = new Map()
    for (const op of operations) {
        const tags = op.tags.length ? op.tags : [qsTr("Sans tag")]
        if (![op.path, op.method, op.summary, ...tags].some(s => s.toLocaleLowerCase().includes(search))) continue
        for (const tag of tags) {
            if (!result.has(tag)) result.set(tag, [])
            result.get(tag).push(op)
        }
    }
    return [...result].sort((a,b) => a[0].localeCompare(b[0]))
}

function resolve(document, obj) {
    if (!obj?.$ref?.startsWith("#/")) return obj || {}
    return obj.$ref.slice(2).split("/").reduce((o,k) => o?.[k.replace(/~1/g,"/").replace(/~0/g,"~")], document) || obj
}

function schemaName(schema) {
    if (!schema) return ""
    if (schema.$ref) return schema.$ref.split("/").pop()
    if (schema.type === "array") return (schemaName(schema.items) || "any") + "[]"
    return String(schema.type || "")
}

function details(document, entry) {
    if (!entry) return []
    const blocks = []
    function add(label, rows, empty) { blocks.push({label:label, rows:rows, empty:empty}) }
    function field(name, value, mime, schema) { return {name:name, description:value || "", mime:mime || "", schema:schema || null} }
    function media(object, name) {
        return Object.entries(object.content || {}).map(([type, media]) =>
            field(name, object.description, type, media.schema))
    }
    add(qsTr("Paramètres"), entry.parameters.map(p => {
        const item = resolve(document, p)
        return field(item.name || p.$ref, [item.in, schemaName(item.schema), item.description].filter(Boolean).join(" · "))
    }), qsTr("Aucun paramètre."))
    const body = resolve(document, entry.operation.requestBody)
    const bodyRows = media(body, "")
    if (!bodyRows.length && body.description) bodyRows.push(field("", body.description))
    add(qsTr("Corps de la requête"), bodyRows, qsTr("Aucun corps."))
    const responses = []
    for (const [code, ref] of Object.entries(entry.operation.responses || {})) {
        const response = resolve(document, ref)
        const formats = media(response, code)
        responses.push(...(formats.length ? formats : [field(code, response.description)]))
    }
    add(qsTr("Réponses"), responses, qsTr("Aucune réponse documentée."))
    return blocks
}
