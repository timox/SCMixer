.pragma library
// Modèle de la carte des couloirs (design system, Couloirs § 9) : groupes (couloirs racine), sous-groupes
// (bandes), nœuds typés et liens, sur le modèle de React Flow ({id, parentId}, poignées nommées,
// liens {source, sourceHandle, target, targetHandle}). Aucune dépendance à QML : testé sous Node
// (desktop/tests/lane-map.test.mjs).
//
// Deux états d'une étape, jamais confondus (§ 9.2 bis) :
// - bypassed : état audio, lu dans le moteur (step.bypass) ;
// - hidden   : choix de présentation de la vue (réglages locaux), effectif seulement si l'étape est contournée.

const bandRoles = {
    2: ["bandLow", "bandHigh"], 3: ["bandLow", "bandMid", "bandHigh"],
    4: ["bandLow", "bandLowMid", "bandHighMid", "bandHigh"],
    5: ["bandLow", "bandLowMid", "bandMid", "bandHighMid", "bandHigh"],
    6: ["bandLow", "bandLowMid", "bandMid", "bandHighMid", "bandHigh", "bandAir"]
}
const kindOrder = {source: 0, bus: 1, output: 2}

function hiddenKey(ownerId, stepId) { return ownerId + "/" + stepId }

// Une étape n'est masquée que si la vue l'a demandé ET que le moteur la dit contournée : une étape
// redevenue active réapparaît d'elle-même.
function isHidden(hidden, ownerId, step) {
    return step?.bypass === true && hidden?.[hiddenKey(ownerId, step.id)] === true
}

function nodeKind(step) {
    if (step.type === "splitter" || step.type === "sum") return step.type
    if (step.bypass === true) return "bypassed"
    if (step.type === "selector") return "selector"
    if (step.type === "vst3") return "vst3"
    return "treatment"
}

// Couloir racine d'un couloir de bande (parentLaneId en chaîne), lui-même sinon.
function rootId(lanes, laneId) {
    const byId = new Map(lanes.map(l => [l.id, l]))
    let lane = byId.get(laneId), guard = 0
    while (lane?.kind === "band" && lane.parentLaneId && byId.has(lane.parentLaneId) && guard++ < 16)
        lane = byId.get(lane.parentLaneId)
    return lane?.id ?? laneId
}

// Couloir relu (GET /api/lanes/:id) appliqué sur la liste : rend la nouvelle liste et le couloir racine
// touché, ou changed:false quand la révision est déjà connue et le contenu identique.
function mergeLane(lanes, lane) {
    const index = lanes.findIndex(l => l.id === lane.id)
    if (index >= 0) {
        const current = lanes[index]
        if (current.revision > lane.revision || JSON.stringify(current) === JSON.stringify(lane))
            return {lanes, changed: false, root: rootId(lanes, lane.id)}
        const next = lanes.slice()
        next[index] = lane
        return {lanes: next, changed: true, root: rootId(next, lane.id)}
    }
    // Nouveau couloir : un couloir de bande suit son parent, un couloir racine se range avec son espèce.
    const next = lanes.slice()
    const parent = lane.kind === "band" ? lanes.findIndex(l => l.id === lane.parentLaneId) : -1
    let at = next.length
    if (parent >= 0) at = parent + 1
    else if (lane.kind in kindOrder) {
        const after = next.findIndex(l => l.kind !== "band" && kindOrder[l.kind] > kindOrder[lane.kind])
        if (after >= 0) at = after
    }
    next.splice(at, 0, lane)
    return {lanes: next, changed: true, root: rootId(next, lane.id)}
}

function removeLane(lanes, laneId) {
    if (!lanes.some(l => l.id === laneId)) return {lanes, changed: false, root: laneId}
    const root = rootId(lanes, laneId)
    return {lanes: lanes.filter(l => l.id !== laneId), changed: true, root: root === laneId ? laneId : root}
}

// Couloirs à relire en plus du couloir annoncé : les destinations ajoutées ou retirées, dont les champs
// calculés (envois reçus, suppression possible, boucles) dépendent des autres couloirs.
function relatedLanes(previous, lane) {
    const ids = new Set()
    for (const d of [...(previous?.destinations || []), ...(lane?.destinations || [])])
        if (d?.kind === "lane" && d.laneId) ids.add(d.laneId)
    const before = JSON.stringify(previous?.destinations || []), after = JSON.stringify(lane?.destinations || [])
    return before === after ? [] : Array.from(ids)
}

// Une étape « ajoutée » par l'utilisateur (au-delà de la chaîne fixe) : sert au filtre « Avec traitements ».
function isTreatment(step) {
    return step.canRemove === true || ["splitter", "vst3", "selector"].includes(step.type)
}

// Mini-chaîne d'un groupe replié (§ 9.1) : un élément par étape affichée, le répartiteur en « ⑂ n »
// suivi des pastilles de bande, puis « Σ ».
function miniChain(lane, byId, hidden, label) {
    const items = []
    for (const step of lane.steps || []) {
        if (isHidden(hidden, lane.id, step)) continue
        if (step.type === "sum") { items.push({kind: "sum", text: "Σ", step: step.id}); continue }
        if (step.type === "splitter") {
            const bands = step.bands || []
            items.push({kind: "splitter", text: "⑂ " + bands.length, step: step.id})
            bands.forEach((band, i) => items.push({kind: "band", text: String(i + 1), role: bandRoles[bands.length]?.[i] || "",
                                                    band: band.laneId}))
            continue
        }
        items.push({kind: nodeKind(step), text: label(lane, step), step: step.id})
    }
    return items
}

// Somme qui ferme le répartiteur splitterId, cherchée après la position from (boucle sans fermeture :
// QV4-CLONEBLOCK, desktop/tests/qv4-cloneblock.test.mjs).
function sumAfter(steps, from, splitterId) {
    for (let j = from + 1; j < steps.length; j++)
        if (steps[j].type === "sum" && steps[j].splitterId === splitterId) return j
    return -1
}

// Description d'un groupe : ses nœuds, ses sous-groupes de bande et ses liens internes.
function describeGroup(lanes, lane, opts) {
    const byId = new Map(lanes.map(l => [l.id, l]))
    const hidden = opts?.hidden || {}
    const showHidden = opts?.showHidden === true || opts?.reveal?.[lane.id] === true
    const label = opts?.label || ((l, s) => s.stage || s.type)
    const nodes = [], bands = [], edges = []
    let hiddenCount = 0, bypassedCount = 0, activeCount = 0, treatments = 0
    function link(source, sourceHandle, target, targetHandle, kind) {
        edges.push({id: source + ":" + sourceHandle + "→" + target + ":" + targetHandle, source, sourceHandle, target, targetHandle, kind})
    }
    // Parcourt la chaîne d'un couloir (racine ou bande) ; rend le dernier point de sortie {node, handle, through}.
    function visit(owner, parentBand, depth, from) {
        let previous = from
        const steps = owner.steps || []
        for (let i = 0; i < steps.length; i++) {
            const step = steps[i]
            if (step.bypass === true) ++bypassedCount
            else ++activeCount
            if (isTreatment(step)) ++treatments
            const masked = isHidden(hidden, owner.id, step)
            if (masked) ++hiddenCount
            if (masked && !showHidden) {
                // Le lien traverse l'étape masquée sans gélule, en pointillé (passage dans une étape contournée).
                if (previous) previous = Object.assign({}, previous, {through: true})
                continue
            }
            const kind = nodeKind(step)
            const node = {id: step.id, kind, step, owner: owner.id, band: parentBand, depth,
                          hidden: masked, bypassed: step.bypass === true}
            nodes.push(node)
            if (previous)
                link(previous.node, previous.handle, node.id, "in",
                     previous.through || previous.bypassed || kind === "bypassed" ? "bypass" : "chain")
            previous = {node: node.id, handle: "out", bypassed: kind === "bypassed"}
            if (step.type !== "splitter") continue
            const sumIndex = sumAfter(steps, i, step.id)
            const sum = steps[sumIndex]
            const count = (step.bands || []).length
            node.bandHandles = (step.bands || []).map((b, n) => ({handle: "band-" + (n + 1), number: n + 1, role: bandRoles[count]?.[n] || ""}))
            const exits = []
            ;(step.bands || []).forEach((band, n) => {
                const child = byId.get(band.laneId)
                const handle = "band-" + (n + 1)
                const sub = {id: band.laneId, parent: owner.id, splitter: step.id, number: n + 1, count,
                             role: bandRoles[count]?.[n] || "", fromHz: band.fromHz ?? null, toHz: band.toHz ?? null,
                             lane: child || null, depth: depth + 1, mute: child?.mute === true, solo: band.solo === true || child?.solo === true,
                             canSolo: child?.canSolo === true || band.canSolo === true, canMute: child?.canMute === true}
                bands.push(sub)
                const end = child ? visit(child, band.laneId, depth + 1, {node: step.id, handle}) : {node: step.id, handle}
                exits.push({end, handle})
            })
            if (sum) {
                const sumNode = {id: sum.id, kind: "sum", step: sum, owner: owner.id, band: parentBand, depth,
                                 hidden: false, bypassed: sum.bypass === true,
                                 bandHandles: node.bandHandles.map(h => Object.assign({}, h))}
                nodes.push(sumNode)
                for (const exit of exits)
                    link(exit.end.node, exit.end.handle, sum.id, exit.handle, exit.end.through || exit.end.bypassed ? "bypass" : "chain")
                previous = {node: sum.id, handle: "out", bypassed: false}
                i = sumIndex
            }
        }
        return previous
    }
    const entry = {node: lane.id, handle: "entry"}
    const last = visit(lane, null, 0, entry)
    const output = {id: lane.id + "#out", kind: "output", step: null, owner: lane.id, band: null, depth: 0,
                    hidden: false, bypassed: false, destinations: lane.destinations || []}
    nodes.push(output)
    link(last.node, last.handle, output.id, "in", last.through || last.bypassed ? "bypass" : "chain")
    const senders = lanes.filter(l => l.kind !== "band" && (l.destinations || []).some(d => d.kind === "lane" && d.laneId === lane.id))
    return {
        id: lane.id, lane, kind: lane.kind, name: lane.name || lane.id, nodes, bands, edges,
        mini: miniChain(lane, byId, showHidden ? {} : hidden, label),
        hiddenCount, bypassedCount, activeCount, treatments,
        senders: senders.map(l => l.id),
        sends: (lane.destinations || []).filter(d => d.kind === "lane").map(d => ({target: d.laneId, mute: d.mute === true})),
        physical: (lane.destinations || []).filter(d => d.kind === "physical"),
        muted: lane.mute === true, solo: lane.solo === true
    }
}

function roots(lanes) {
    return lanes.filter(l => l.kind !== "band")
        .map((l, i) => ({l, i}))
        .sort((a, b) => (kindOrder[a.l.kind] ?? 3) - (kindOrder[b.l.kind] ?? 3) || a.i - b.i)
        .map(e => e.l)
}

function describe(lanes, opts) {
    const groups = {}
    const order = []
    for (const lane of roots(lanes)) {
        groups[lane.id] = describeGroup(lanes, lane, opts)
        order.push(lane.id)
    }
    return {order, groups}
}

// Mise à jour ciblée : seuls les groupes cités sont recalculés, les autres gardent le même objet
// (la vue ne les redessine pas). Rend le nouveau modèle et la liste des groupes touchés.
function update(previous, lanes, touched, opts) {
    const order = roots(lanes).map(l => l.id)
    const groups = {}
    const changed = []
    const wanted = new Set(touched)
    // Un changement d'envois modifie le compteur « n envois » du groupe de destination.
    for (const id of touched) {
        const lane = lanes.find(l => l.id === id)
        for (const d of [...(previous?.groups?.[id]?.sends || []), ...((lane?.destinations || []).filter(d => d.kind === "lane").map(d => ({target: d.laneId})))])
            wanted.add(d.target)
    }
    for (const id of order) {
        const old = previous?.groups?.[id]
        if (old && !wanted.has(id)) { groups[id] = old; continue }
        groups[id] = describeGroup(lanes, lanes.find(l => l.id === id), opts)
        changed.push(id)
    }
    const sameOrder = previous && previous.order.length === order.length && previous.order.every((id, i) => id === order[i])
    return {model: {order: sameOrder ? previous.order : order, groups}, touched: changed}
}

// Filtres de la barre (§ 9.4) : compte et appartenance.
function matches(group, filter, query) {
    if (filter === "treatments" && group.treatments === 0) return false
    if (filter === "monitor" && !group.muted && !group.solo) return false
    const q = (query || "").trim().toLowerCase()
    return !q || group.name.toLowerCase().includes(q) || group.id.toLowerCase().includes(q)
}
function counts(model) {
    const all = model.order.map(id => model.groups[id])
    return {all: all.length, treatments: all.filter(g => g.treatments > 0).length,
            monitor: all.filter(g => g.muted || g.solo).length}
}

// ---------------------------------------------------------------------------------------------------
// Disposition d'un groupe ouvert. m : métriques (jetons du thème), width : largeur disponible.
// Rend {positions:{nodeId:{x,y,w,h}}, frames:{bandId:{x,y,w,h}}, width, height} relatifs au corps du groupe.
function nodeSize(node, m) {
    if (node.kind === "bypassed") return {w: m.pillWidth, h: m.pillHeight}
    if (node.kind === "output") return {w: m.outputWidth, h: m.outputHeight}
    return {w: m.nodeWidth, h: m.compact ? m.nodeHeaderHeight : m.nodeHeight}
}

function layoutGroup(group, width, m) {
    const positions = {}, frames = {}
    const byOwner = {}
    for (const node of group.nodes) (byOwner[node.owner] = byOwner[node.owner] || []).push(node)
    const bandsBySplitter = {}
    for (const band of group.bands) (bandsBySplitter[band.splitter] = bandsBySplitter[band.splitter] || []).push(band)
    // Les nœuds d'un couloir sont posés en flux ; un répartiteur ouvre une rangée de sous-groupes.
    function flow(ownerId, available, originX, originY, withOutput) {
        let x = 0, y = 0, rowHeight = 0, right = 0
        const list = (byOwner[ownerId] || []).filter(n => n.kind !== "output" || withOutput)
        const nodes = list.filter(n => n.band === (ownerId === group.id ? null : ownerId) || n.kind === "output")
        function newline() { if (x > 0) { y += rowHeight + m.rowGap; x = 0; rowHeight = 0 } }
        for (const node of nodes) {
            const size = nodeSize(node, m)
            if (x > 0 && x + size.w > available) newline()
            const yOffset = node.kind === "bypassed" || node.kind === "output"
                ? (m.compact ? 0 : (m.nodeHeaderHeight - size.h) / 2) : 0
            positions[node.id] = {x: originX + x, y: originY + y + Math.max(0, yOffset), w: size.w, h: size.h}
            x += size.w + m.nodeGap
            right = Math.max(right, x - m.nodeGap)
            rowHeight = Math.max(rowHeight, size.h + Math.max(0, yOffset))
            if (node.kind !== "splitter") continue
            const subs = bandsBySplitter[node.id] || []
            if (!subs.length) continue
            newline()
            y += m.bandTabHeight / 2
            // Sous-groupes côte à côte sous le répartiteur, passage à la ligne si la largeur manque.
            const across = Math.max(1, Math.min(subs.length, Math.floor((available + m.bandGap) / (m.nodeWidth + 2 * m.bandPadding + m.bandGap))))
            const boxWidth = Math.max(m.nodeWidth + 2 * m.bandPadding, (available - m.bandGap * (across - 1)) / across)
            let bx = 0, tallest = 0
            subs.forEach((band, i) => {
                if (i && i % across === 0) { y += tallest + m.bandGap; bx = 0; tallest = 0 }
                const inner = flow(band.id, boxWidth - 2 * m.bandPadding, originX + bx + m.bandPadding,
                                   originY + y + m.bandTabHeight / 2 + m.bandPadding, false)
                // Le cadre épouse son contenu (au moins une carte), comme dans la maquette CarteCouloirsDetail.
                const w = Math.max(inner.width, m.nodeWidth) + 2 * m.bandPadding
                const h = Math.max(inner.height, m.compact ? m.nodeHeaderHeight : m.pillHeight) + m.bandTabHeight / 2 + 2 * m.bandPadding
                frames[band.id] = {x: originX + bx, y: originY + y, w, h}
                tallest = Math.max(tallest, h)
                right = Math.max(right, bx + w)
                bx += w + m.bandGap
            })
            y += tallest + m.rowGap
            x = 0; rowHeight = 0
        }
        return {width: right, height: y + rowHeight}
    }
    const size = flow(group.id, Math.max(m.nodeWidth, width), 0, 0, true)
    return {positions, frames, width: Math.max(size.width, 0), height: size.height}
}

// Poignées en coordonnées du corps de groupe.
function handlePoint(node, box, handle, m) {
    if (handle === "in") return {x: box.x, y: box.y + Math.min(box.h, m.nodeHeaderHeight) / 2, side: "left"}
    if (handle === "out") return {x: box.x + box.w, y: box.y + Math.min(box.h, m.nodeHeaderHeight) / 2, side: "right"}
    const n = Number(String(handle).replace("band-", ""))
    const count = node.bandHandles?.length || 1
    if (node.kind === "splitter") {
        // Bord bas, de droite à gauche comme dans la maquette (la dernière bande sous l'angle droit).
        const step = Math.min(2 * m.handleSpacing, (box.w - 2 * m.handleInset) / Math.max(1, count - 1))
        return {x: box.x + box.w - m.handleInset - (count - n) * step, y: box.y + box.h, side: "bottom"}
    }
    // Somme : bord gauche, une poignée par bande, empilées.
    return {x: box.x, y: box.y + m.handleInset + (n - 1) * m.handleSpacing, side: "left"}
}

// Tracé orthogonal à coudes arrondis (chemin SVG) entre deux poignées.
function route(a, b, m, laneGap) {
    const r = m.linkRadius
    const pts = [[a.x, a.y]]
    const gap = laneGap ?? m.rowGap / 2
    if (a.side === "bottom") {
        const midY = b.y - Math.max(r * 2, Math.min(gap, (b.y - a.y) / 2))
        pts.push([a.x, Math.max(a.y + r, midY)])
        pts.push([b.x - m.linkStub, Math.max(a.y + r, midY)])
        pts.push([b.x - m.linkStub, b.y])
    } else if (Math.abs(a.y - b.y) < 0.5 && b.x >= a.x) {
        // même rangée : trait droit
    } else if (b.x - m.linkStub >= a.x + m.linkStub) {
        const midX = (a.x + b.x) / 2
        pts.push([midX, a.y]); pts.push([midX, b.y])
    } else {
        // retour à la ligne : sort à droite, descend entre les rangées, revient au début de la rangée suivante
        const down = b.y > a.y ? Math.min(b.y - gap, a.y + Math.max(gap, (b.y - a.y) / 2)) : a.y + gap
        pts.push([a.x + m.linkStub, a.y]); pts.push([a.x + m.linkStub, down])
        pts.push([b.x - m.linkStub, down]); pts.push([b.x - m.linkStub, b.y])
    }
    pts.push([b.x, b.y])
    return svgRounded(pts, r)
}

function svgRounded(pts, r) {
    const clean = pts.filter((p, i) => i === 0 || Math.abs(p[0] - pts[i - 1][0]) > 0.01 || Math.abs(p[1] - pts[i - 1][1]) > 0.01)
    let d = "M " + clean[0][0] + " " + clean[0][1]
    for (let i = 1; i < clean.length - 1; i++) {
        const [px, py] = clean[i - 1], [x, y] = clean[i], [nx, ny] = clean[i + 1]
        const l1 = Math.hypot(x - px, y - py), l2 = Math.hypot(nx - x, ny - y)
        const k = Math.min(r, l1 / 2, l2 / 2)
        const ax = x - (x - px) / l1 * k, ay = y - (y - py) / l1 * k
        const bx = x + (nx - x) / l2 * k, by = y + (ny - y) / l2 * k
        d += " L " + ax + " " + ay + " Q " + x + " " + y + " " + bx + " " + by
    }
    const end = clean[clean.length - 1]
    return d + " L " + end[0] + " " + end[1]
}

// Liens d'un groupe ouvert avec leur tracé.
function groupLinks(group, layout, m, entry) {
    const nodes = new Map(group.nodes.map(n => [n.id, n]))
    const result = []
    for (const edge of group.edges) {
        const tb = layout.positions[edge.target]
        let a
        if (edge.source === group.id) a = entry
        else {
            const sb = layout.positions[edge.source]
            if (!sb) continue
            a = handlePoint(nodes.get(edge.source), sb, edge.sourceHandle, m)
        }
        if (!tb || !a) continue
        const b = handlePoint(nodes.get(edge.target), tb, edge.targetHandle, m)
        result.push(Object.assign({}, edge, {path: route(a, b, m), from: a, to: b}))
    }
    return result
}

// ---------------------------------------------------------------------------------------------------
// Disposition de la carte (§ 9.1, ordre) : sources en colonnes, bus et sorties dans une colonne à droite.
// Avec un groupe ouvert, les groupes repliés forment une colonne à gauche et les groupes ouverts
// occupent le reste de la largeur.
function layoutMap(model, opts, m) {
    const ids = Array.from(model.order).filter(id => opts.visible ? opts.visible(model.groups[id]) : true)
    const open = ids.filter(id => opts.expanded?.[id] && !m.collapseAll)
    const boxes = {}, bodies = {}
    // Groupe replié : en-tête, filet, mini-chaîne entre deux marges.
    const collapsedHeight = g => m.groupHeaderHeight + m.miniHeight * Math.max(1, Math.ceil(g.mini.length / m.miniPerRow)) + 2 * m.groupPadding
    let width = 0, height = 0, summary = null
    if (!open.length) {
        const sources = ids.filter(id => model.groups[id].kind === "source")
        const side = ids.filter(id => model.groups[id].kind !== "source")
        // Rangées remplies de gauche à droite (maquette CarteCouloirsEnsemble : vlc, mixxx, src-2…).
        const fit = Math.floor((m.viewWidth - m.groupWidth - m.sideGap + m.columnGap) / (m.groupWidth + m.columnGap))
        const columns = Math.max(1, Math.min(m.maxColumns || 3, fit, sources.length || 1))
        // Les colonnes de sources se partagent la largeur laissée par la colonne de droite (maquette à 60 %).
        const columnWidth = Math.max(m.groupWidth, (m.viewWidth - m.groupWidth - m.sideGap - (columns - 1) * m.columnGap) / columns)
        const rowHeights = []
        sources.forEach((id, i) => { const r = Math.floor(i / columns); rowHeights[r] = Math.max(rowHeights[r] || 0, collapsedHeight(model.groups[id])) })
        sources.forEach((id, i) => {
            const c = i % columns, r = Math.floor(i / columns)
            let y = 0
            for (let k = 0; k < r; k++) y += rowHeights[k] + m.groupGap
            boxes[id] = {x: c * (columnWidth + m.columnGap), y, w: columnWidth, h: collapsedHeight(model.groups[id])}
        })
        const sideX = sources.length ? columns * (columnWidth + m.columnGap) - m.columnGap + m.sideGap : 0
        let y = 0
        for (const id of side) {
            boxes[id] = {x: sideX, y, w: m.groupWidth, h: collapsedHeight(model.groups[id])}
            y += boxes[id].h + m.groupGap
        }
        // Carte « Sorties physiques » sous la colonne de droite (maquette CarteCouloirsEnsemble).
        const outputs = side.filter(id => model.groups[id].physical.length > 0)
        const physical = outputs.length ? {x: sideX, y: y + m.groupGap, w: m.groupWidth, h: m.summaryHeight + m.miniHeight, lanes: outputs} : null
        for (const id in boxes) { width = Math.max(width, boxes[id].x + boxes[id].w); height = Math.max(height, boxes[id].y + boxes[id].h) }
        if (physical) { width = Math.max(width, physical.x + physical.w); height = Math.max(height, physical.y + physical.h) }
        return {boxes, bodies, width, height, summary, sideX, physical}
    }
    // Colonne gauche : la sélection, puis les couloirs qui alimentent un groupe ouvert, puis les autres,
    // tant que la hauteur le permet ; le reste se résume en « + n couloirs repliés ».
    const closed = ids.filter(id => !open.includes(id))
    const feeders = new Set(open.reduce((all, id) => all.concat(model.groups[id].senders), []))
    const ranked = closed.slice().sort((a, b) => (b === opts.selected) - (a === opts.selected)
                                                 || feeders.has(b) - feeders.has(a) || closed.indexOf(a) - closed.indexOf(b))
    let y = 0
    const shown = []
    for (const id of ranked) {
        const h = collapsedHeight(model.groups[id])
        if (shown.length && y + h + m.summaryHeight + m.groupGap > m.viewHeight) break
        boxes[id] = {x: 0, y, w: m.groupWidth, h}
        shown.push(id)
        y += h + m.groupGap
    }
    if (shown.length < ranked.length) {
        summary = {x: 0, y, w: m.groupWidth, h: m.summaryHeight, count: ranked.length - shown.length}
        y += m.summaryHeight + m.groupGap
    }
    const left = m.groupWidth + m.sideGap
    const available = Math.max(m.nodeWidth + 2 * m.groupPadding, m.viewWidth - left)
    let oy = 0
    for (const id of open) {
        const body = layoutGroup(model.groups[id], available - 2 * m.groupPadding, m)
        bodies[id] = body
        const h = m.groupHeaderHeight + body.height + 2 * m.groupPadding
        boxes[id] = {x: left, y: oy, w: available, h, open: true}
        oy += h + m.groupGap
    }
    width = left + available
    height = Math.max(y, oy)
    return {boxes, bodies, width, height, summary, sideX: left, physical: null}
}

// Envois tracés pour le seul groupe sélectionné ou survolé (§ 9.4).
function sendLinks(model, layout, focusId, m) {
    const group = model.groups[focusId]
    const from = layout.boxes[focusId]
    if (!group || !from) return []
    const result = []
    const a = {x: from.x + from.w, y: from.y + m.groupHeaderHeight / 2, side: "right"}
    for (const send of group.sends) {
        const to = layout.boxes[send.target]
        if (!to) continue
        const b = {x: to.x, y: to.y + m.groupHeaderHeight / 2, side: "left"}
        result.push({id: focusId + "→" + send.target, source: focusId, target: send.target, mute: send.mute,
                     path: route(a, b, m, m.columnGap / 2)})
    }
    // Envois reçus : tracés depuis chaque groupe qui alimente le groupe désigné.
    for (const sender of group.senders) {
        const box = layout.boxes[sender]
        if (!box) continue
        const s = {x: box.x + box.w, y: box.y + m.groupHeaderHeight / 2, side: "right"}
        const b = {x: from.x, y: from.y + m.groupHeaderHeight / 2, side: "left"}
        result.push({id: sender + "→" + focusId, source: sender, target: focusId, mute: false, path: route(s, b, m, m.columnGap / 2)})
    }
    return result
}

// Zoom qui fait tenir toute la carte dans la fenêtre.
function fitZoom(contentWidth, contentHeight, viewWidth, viewHeight, min, max) {
    if (!(contentWidth > 0 && contentHeight > 0)) return 1
    return Math.max(min, Math.min(max, Math.min(viewWidth / contentWidth, viewHeight / contentHeight)))
}
