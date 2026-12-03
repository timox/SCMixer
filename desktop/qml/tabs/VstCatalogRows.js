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
