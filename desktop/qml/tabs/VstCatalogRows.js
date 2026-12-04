.pragma library

function normalized(path) {
    return path.replace(/\\/g, "/").replace(/\/+$/, "").toLowerCase()
}

function describe(path, roots) {
    const clean = path.replace(/\\/g, "/")
    const key = normalized(clean)
    const root = roots.find(candidate => key.startsWith(candidate + "/"))
    const relative = root ? clean.slice(root.length + 1) : clean
    const slash = relative.indexOf("/")
    const group = root ? (slash < 0 ? "" : relative.slice(0, slash))
                       : clean.slice(0, clean.lastIndexOf("/"))
    return {root: root || "", group: group, key: (root || "") + "/" + group.toLowerCase(),
            location: relative.replace(/\//g, "\\")}
}

function inventory(effects, directories) {
    const roots = directories.map(normalized).sort((a, b) => b.length - a.length)
    return effects.map(effect => Object.assign({}, effect, describe(effect.path, roots)))
}

function rows(effects, query, grouped, collapsed) {
    const term = query.trim().toLowerCase()
    const matches = term ? effects.filter(e => (e.name + " " + e.path + " " + e.group).toLowerCase().includes(term)) : effects
    if (!grouped) return matches
    const groups = new Map()
    for (const effect of matches) {
        if (!groups.has(effect.key)) groups.set(effect.key, [])
        groups.get(effect.key).push(effect)
    }
    const result = []
    for (const key of Array.from(groups.keys()).sort()) {
        const members = groups.get(key)
        result.push({header: true, key: key, group: members[0].group, count: members.length})
        if (term || !collapsed.includes(key)) result.push(...members)
    }
    return result
}

function incidentRows(issues, query, byCause, closed, expanded) {
    const term = query.trim().toLowerCase()
    const matches = issues.map(i => i.cause ? i : {id:i.path, file:i.path, name:i.path, folder:"", raw:i.message,
        stage:"analysis", cause:{key:"other", label:qsTr("Autre échec"), detail:""}})
        .filter(i => !term || [i.name, i.folder, i.file].some(v => (v || "").toLowerCase().includes(term)))
    function group(items, field) {
        const buckets = new Map()
        for (const i of items) {
            const key = field(i)
            if (!buckets.has(key)) buckets.set(key, [])
            buckets.get(key).push(i)
        }
        return Array.from(buckets.entries())
    }
    const rows = []
    function folders(items, parentKey) {
        for (const [name, files] of group(items, i => i.folder || "").sort((a,b) => a[0].localeCompare(b[0]))) {
            const key = JSON.stringify([parentKey, name])
            rows.push({kind:"folder",key,name,count:files.length})
            if (closed.includes(key)) continue
            files.sort((a,b) => a.name.localeCompare(b.name))
            const limit = expanded.includes(key) ? files.length : 6
            for (const i of files.slice(0, limit)) rows.push({kind:"issue", issue:i, key:i.id})
            if (files.length > limit) rows.push({kind:"more", key, count:files.length-limit})
        }
    }
    if (!byCause) folders(matches, null)
    else for (const [key, items] of group(matches, i => i.cause.key).sort((a,b) => b[1].length-a[1].length || a[0].localeCompare(b[0]))) {
        rows.push({kind:"cause",key,cause:items[0].cause,count:items.length, files:items.map(i=>i.file).filter(f=>/\.vst3$/i.test(f))})
        if (!closed.includes(key)) folders(items, key)
    }
    return rows
}
