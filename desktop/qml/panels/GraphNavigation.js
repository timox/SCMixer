.pragma library

// Les identités et l'ordre proviennent intégralement du même relevé.
function index(snapshot) {
    const byId = new Map()
    let root = null
    for (const item of snapshot.groups || []) {
        const server = item.parent == null
        const title = server ? qsTr("Serveur SC") : qsTr("Groupe #%1").arg(item.nodeId)
        const entry = {item, category: server ? "server" : "group", kind: "group",
            label: !server && item.hints?.label ? title + " · " + item.hints.label : title}
        byId.set(item.id, entry)
        if (server) root = item.id
    }
    for (const item of snapshot.nodes || []) {
        byId.set(item.id, {item, category:"node", kind:item.hints?.kind || "synth",
                          label:item.hints?.label || item.synthDef || qsTr("Nœud #%1").arg(item.nodeId)})
    }
    for (const item of snapshot.buses || []) {
        byId.set(item.id, {item, category:"bus", kind:"bus", label:qsTr("Bus %1").arg(range(item))})
    }
    const model = {byId, root, busesByGroup:new Map()}
    for (const bus of snapshot.buses || []) {
        const trail = path(model, bus.id)
        const owner = trail[trail.length - 2]?.item.id
        if (!owner) continue
        if (!model.busesByGroup.has(owner)) model.busesByGroup.set(owner, [])
        model.busesByGroup.get(owner).push(bus.id)
    }
    return model
}

function channelRange(port) {
    const end = port.first + port.width - 1
    return port.width === 1 ? String(port.first) : port.first + "–" + end
}

function range(port) {
    return channelRange(port) + " · " + (port.width === 1 ? qsTr("1 canal") : qsTr("%1 canaux").arg(port.width))
}

function ancestry(model, id) {
    const path = [], seen = new Set()
    let entry = model.byId.get(id)
    while (entry && !seen.has(entry.item.id)) {
        seen.add(entry.item.id)
        path.unshift(entry)
        entry = model.byId.get(entry.item.parent)
    }
    return path
}

function path(model, id) {
    const selected = model.byId.get(id)
    if (!selected || selected.category !== "bus") return ancestry(model, id)
    const endpoints = [...new Set(selected.item.writers.concat(selected.item.readers))]
    let common = null
    for (const endpoint of endpoints) {
        const parentPath = ancestry(model, model.byId.get(endpoint)?.item.parent)
        if (common === null) common = parentPath
        else common = common.filter((entry, i) => entry === parentPath[i])
    }
    return (common?.length ? common : ancestry(model, model.root)).concat(selected)
}

function zone(entry, trail, theme) {
    const pos = trail.indexOf(entry)
    if (pos < 0) return "transparent"
    if (entry.category === "bus") return theme.busLane
    if (entry.category === "node") return theme.selectionZone4
    if (entry.category === "server") return theme.selectionZone1
    const groups = trail.filter(e => e.category === "group")
    const distance = groups.length - groups.indexOf(entry)
    return distance === 1 ? theme.selectionZone3 : distance === 2 ? theme.selectionZone2 : theme.selectionZone1
}

function treeRows(model, folded) {
    if (!model.root) return []
    const result = [], seen = new Set(), stack = [{id:model.root, branches:[]}]
    while (stack.length) {
        const {id, branches} = stack.pop(), entry = model.byId.get(id)
        if (!entry || seen.has(id)) continue
        seen.add(id)
        const children = (entry.item.children || []).concat(model.busesByGroup.get(id) || []).filter(key => model.byId.has(key))
        result.push({entry, branches, hasChildren: children.length > 0})
        if (folded[id]) continue
        for (let i = children.length - 1; i >= 0; --i) stack.push({id:children[i], branches:branches.concat(i < children.length - 1)})
    }
    return result
}

// Un point sur le rail marque une jonction. Les traversées orthogonales sans point restent indépendantes.
function unconnectedPassages(diagram) {
    const rails = diagram.strokes.filter(s => s.role === "trunk")
    const dots = new Set(diagram.pins.map(p => JSON.stringify([p.bus,Math.round(p.x),Math.round(p.y)])))
    const crossings = new Set()
    for (const rail of rails) {
        const [start,end] = rail.points, x = start[0]
        for (const stroke of diagram.strokes) {
            if (stroke.bus === rail.bus) continue
            for (let i=1; i<stroke.points.length; ++i) {
                const [x0,y] = stroke.points[i-1], [x1,y1] = stroke.points[i]
                if (y !== y1 || x <= Math.min(x0,x1) || x >= Math.max(x0,x1)) continue
                if (y <= Math.min(start[1],end[1]) || y >= Math.max(start[1],end[1])) continue
                if (!dots.has(JSON.stringify([rail.bus,x,y]))) crossings.add(JSON.stringify([x,y]))
            }
        }
    }
    return crossings.size
}
