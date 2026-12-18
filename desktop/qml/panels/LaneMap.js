.pragma library
// Modèle des cartes de couloir (design system, Couloirs § 9.2, 9.3 et § 10) : une carte commune,
// sous-groupes (bandes), nœuds typés et liens, sur le modèle de React Flow ({id, parentId}, poignées
// nommées, liens {source, sourceHandle, target, targetHandle}). Aucune dépendance à QML : testé sous
// Node (desktop/tests/lane-map.test.mjs).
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

// Étape fixe : étape de traitement de la chaîne du moteur, pas une copie ajoutée par l'utilisateur.
function isFixed(step) {
    return step?.type === "processing" && !step.custom
}

// Étape fixe absente du moteur (couloir vide, `inserted` false) : elle n'a aucun nœud dans scsynth. Ni
// active ni contournée, elle n'est jamais dessinée ni comptée ; « Insérer ici » la met à sa place fixe.
function isAbsent(step) {
    return isFixed(step) && step.inserted === false
}

// Une étape n'est cachée que si le moteur la dit contournée (une étape active est toujours affichée, et
// une étape redevenue active réapparaît d'elle-même) ET que la vue l'a demandé : masquage explicite, ou
// règle par défaut « Cacher les étapes contournées » pour une étape fixe que l'on n'a pas fait apparaître
// (Couloirs § 10.4). hidden et shown sont des réglages locaux {"couloir/étape": true}.
function isHidden(hidden, ownerId, step, opts) {
    if (step?.bypass !== true) return false
    const key = hiddenKey(ownerId, step.id)
    if (hidden?.[key] === true) return true
    return opts?.hideBypassedFixed === true && isFixed(step) && opts?.shown?.[key] !== true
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

// Une étape « ajoutée » par l'utilisateur (au-delà de la chaîne fixe).
function isTreatment(step) {
    return step.canRemove === true || ["splitter", "vst3", "selector"].includes(step.type)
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
    const nodes = [], bands = [], edges = []
    let currentOwner = lane.id
    let hiddenCount = 0, bypassedCount = 0, activeCount = 0, treatments = 0
    function link(source, sourceHandle, target, targetHandle, kind, skipped, absent) {
        edges.push({id: source + ":" + sourceHandle + "→" + target + ":" + targetHandle, source, sourceHandle, target, targetHandle, kind,
                    skipped: skipped || [], absent: absent || [], owner: currentOwner})
    }
    // Mesure du spectre posée après une étape (point « couloir@étape », réglage local de la vue) : un nœud de
    // la carte, traversé par le signal sans le modifier. Rend le nouveau point de sortie, ou previous.
    function probeAfter(owner, step, parentBand, depth, previous) {
        const point = owner.id + "@" + step.id
        if (!previous) return previous
        for (const kind of ["note", "beat"]) {
            if (kind === "beat" ? opts?.beatPoint !== point : !opts?.notes?.[point]) continue
            const note = {id: point+"#"+kind, kind, point, after:step.id, step:null, owner:owner.id, band:parentBand, depth, hidden:false, bypassed:false}
            nodes.push(note)
            link(previous.node, previous.handle, note.id, "in", previous.through || previous.bypassed ? "bypass" : "chain",
                 previous.skipped, previous.absent)
            previous = {node:note.id,handle:"out"}
        }
        if (!opts?.spectrumPoints?.[point]) return previous
        const probe = {id: point, kind: "spectrum", point, after: step.id, step: null, owner: owner.id, band: parentBand, depth,
                       hidden: false, bypassed: false}
        nodes.push(probe)
        link(previous.node, previous.handle, probe.id, "in", previous.through || previous.bypassed ? "bypass" : "chain",
             previous.skipped, previous.absent)
        return {node: probe.id, handle: "out", bypassed: false}
    }
    // Parcourt la chaîne d'un couloir (racine ou bande) ; rend le dernier point de sortie {node, handle, through}.
    function visit(owner, parentBand, depth, from) {
        let previous = from
        const steps = owner.steps || []
        const outerOwner = currentOwner
        currentOwner = owner.id
        previous = probeAfter(owner, {id:"entry"}, parentBand, depth, previous)
        for (let i = 0; i < steps.length; i++) {
            const step = steps[i]
            if (isAbsent(step)) {
                // Le lien passe sans rien signaler ; il retient l'étage absent pour « Insérer ici ».
                if (previous) previous = Object.assign({}, previous, {absent: (previous.absent || []).concat([step.id])})
                continue
            }
            if (step.bypass === true) ++bypassedCount
            else ++activeCount
            if (isTreatment(step)) ++treatments
            const masked = isHidden(hidden, owner.id, step, opts)
            if (masked) ++hiddenCount
            if (masked && !showHidden) {
                // Le lien traverse l'étape cachée sans gélule, en pointillé, et compte ce qu'il traverse
                // (pastille ambre, § 10.4).
                if (previous) previous = Object.assign({}, previous, {through: true, skipped: (previous.skipped || []).concat([step.id])})
                // Masquer le traitement laisse en place les annotations du lien.
                previous = probeAfter(owner, step, parentBand, depth, previous)
                continue
            }
            const kind = nodeKind(step)
            const node = {id: step.id, kind, step, owner: owner.id, band: parentBand, depth,
                          hidden: masked, bypassed: step.bypass === true}
            nodes.push(node)
            if (previous)
                link(previous.node, previous.handle, node.id, "in",
                     previous.through || previous.bypassed || kind === "bypassed" ? "bypass" : "chain", previous.skipped, previous.absent)
            previous = {node: node.id, handle: "out", bypassed: kind === "bypassed"}
            if (step.type !== "splitter") {
                previous = probeAfter(owner, step, parentBand, depth, previous)
                continue
            }
            const sumIndex = sumAfter(steps, i, step.id)
            const sum = steps[sumIndex]
            const count = (step.bands || []).length
            node.bandHandles = (step.bands || []).map((b, n) => ({handle: "band-" + (n + 1), number: n + 1, role: ["copy","pairs"].includes(step.mode) ? "" : bandRoles[count]?.[n] || ""}))
            const exits = []
            ;(step.bands || []).forEach((band, n) => {
                const child = byId.get(band.laneId)
                const handle = "band-" + (n + 1)
                const sub = {id: band.laneId, parent: owner.id, splitter: step.id, number: n + 1, count,
                             role: ["copy","pairs"].includes(step.mode) ? "" : bandRoles[count]?.[n] || "", pair: step.mode === "pairs" ? owner.inputPairs?.[n] : undefined, copy: step.mode === "copy", levelDb: child?.levelDb ?? 0, fromHz: band.fromHz ?? null, toHz: band.toHz ?? null,
                             lane: child || null, depth: depth + 1, mute: child?.mute === true, solo: band.solo === true || child?.solo === true,
                             canSolo: child?.canSolo === true || band.canSolo === true, canMute: child?.canMute === true}
                bands.push(sub)
                const end = child ? visit(child, band.laneId, depth + 1, {node: step.id, handle}) : {node: step.id, handle}
                exits.push({end, handle, band: band.laneId})
            })
            if (sum) {
                const sumNode = {id: sum.id, kind: "sum", step: sum, owner: owner.id, band: parentBand, depth,
                                 hidden: false, bypassed: sum.bypass === true,
                                 bandHandles: node.bandHandles.map(h => Object.assign({}, h))}
                nodes.push(sumNode)
                for (const exit of exits) {
                    // Le lien qui rejoint la somme ferme la chaîne de la bande : il appartient au couloir de la bande.
                    currentOwner = exit.band
                    link(exit.end.node, exit.end.handle, sum.id, exit.handle, exit.end.through || exit.end.bypassed ? "bypass" : "chain", exit.end.skipped, exit.end.absent)
                }
                currentOwner = owner.id
                previous = probeAfter(owner, sum, parentBand, depth, {node: sum.id, handle: "out", bypassed: false})
                i = sumIndex
            }
        }
        currentOwner = outerOwner
        return previous
    }
    const entry = {node: lane.id, handle: "entry"}
    const last = visit(lane, null, 0, entry)
    const output = {id: lane.id + "#out", kind: "output", step: null, owner: lane.id, band: null, depth: 0,
                    hidden: false, bypassed: false, destinations: lane.destinations || []}
    nodes.push(output)
    link(last.node, last.handle, output.id, "in", last.through || last.bypassed ? "bypass" : "chain", last.skipped, last.absent)
    const senders = lanes.filter(l => l.kind !== "band" && (l.destinations || []).some(d => d.kind === "lane" && d.laneId === lane.id))
    return {
        id: lane.id, lane, kind: lane.kind, name: lane.name || lane.id, nodes, bands, edges,
        hiddenCount, bypassedCount, activeCount, treatments,
        senders: senders.map(l => l.id),
        sends: (lane.destinations || []).filter(d => d.kind === "lane").map(d => ({target: d.laneId, mute: d.mute === true})),
        physical: (lane.destinations || []).filter(d => d.kind === "physical"),
        muted: lane.mute === true, solo: lane.solo === true
    }
}

// ---------------------------------------------------------------------------------------------------
// Disposition d'un groupe ouvert. m : métriques (jetons du thème), width : largeur disponible.
// Rend {positions:{nodeId:{x,y,w,h}}, frames:{bandId:{x,y,w,h}}, width, height} relatifs au corps du groupe.
function nodeSize(node, m) {
    if (node.kind === "bypassed") return {w: m.pillWidth, h: m.pillHeight}
    if (node.kind === "output") return {w: m.outputWidth, h: m.outputHeight}
    if (node.kind === "spectrum" && !m.compact) {
        const fields = m.spectrumFields?.[node.point]
        const extra = Array.isArray(fields) ? Math.max(0, Math.ceil(fields.length / 2) - 1) : 0
        return {w: m.nodeWidth, h: m.nodeHeight + extra * (m.fieldRowHeight || 0)}
    }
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

// Tracé orthogonal à coudes arrondis entre deux poignées : points du tracé, puis chemin SVG.
function routePoints(a, b, m, laneGap) {
    const r = m.linkRadius
    const pts = [[a.x, a.y]]
    const gap = laneGap ?? m.rowGap / 2
    // Côtés choisis selon la position des blocs (linkSides) : coude au milieu de l'écart.
    if ((a.side === "bottom" && b.side === "top") || (a.side === "top" && b.side === "bottom")) {
        const midY = (a.y + b.y) / 2
        pts.push([a.x, midY]); pts.push([b.x, midY]); pts.push([b.x, b.y])
        return pts
    }
    if (a.side === "left" && b.side === "right") {
        const midX = (a.x + b.x) / 2
        pts.push([midX, a.y]); pts.push([midX, b.y]); pts.push([b.x, b.y])
        return pts
    }
    if (!(a.side === "bottom" && b.side === "left") && !(a.side === "right" && b.side === "left")) {
        // Autres couples (côtés choisis à la main ou poignées de bande) : amorces dans le sens de chaque
        // côté, puis raccord orthogonal entre les amorces.
        const dir = {left: [-1, 0], right: [1, 0], top: [0, -1], bottom: [0, 1]}
        const da = dir[a.side] || dir.right, db = dir[b.side] || dir.left
        const p = [a.x + da[0] * m.linkStub, a.y + da[1] * m.linkStub]
        const q = [b.x + db[0] * m.linkStub, b.y + db[1] * m.linkStub]
        pts.push(p)
        if (da[0] !== 0) {
            const mx = db[0] !== 0 ? (p[0] + q[0]) / 2 : q[0]
            pts.push([mx, p[1]]); pts.push([mx, q[1]])
        } else {
            const my = db[1] !== 0 ? (p[1] + q[1]) / 2 : q[1]
            pts.push([p[0], my]); pts.push([q[0], my])
        }
        pts.push(q); pts.push([b.x, b.y])
        return pts
    }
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
        // retour en arrière : sort à droite, passe entre les rangées, revient par la gauche de la cible
        const down = b.y > a.y ? Math.min(b.y - gap, a.y + Math.max(gap, (b.y - a.y) / 2)) : a.y + gap
        pts.push([a.x + m.linkStub, a.y]); pts.push([a.x + m.linkStub, down])
        pts.push([b.x - m.linkStub, down]); pts.push([b.x - m.linkStub, b.y])
    }
    pts.push([b.x, b.y])
    return pts
}
function route(a, b, m, laneGap) {
    return svgRounded(routePoints(a, b, m, laneGap), m.linkRadius)
}
// Point au milieu d'un tracé (en longueur) : point d'insertion « + » et pastille des étapes cachées.
function midPoint(pts) {
    let total = 0
    for (let i = 1; i < pts.length; i++) total += Math.hypot(pts[i][0] - pts[i - 1][0], pts[i][1] - pts[i - 1][1])
    let rest = total / 2
    for (let i = 1; i < pts.length; i++) {
        const l = Math.hypot(pts[i][0] - pts[i - 1][0], pts[i][1] - pts[i - 1][1])
        if (rest <= l && l > 0) {
            const k = rest / l
            return {x: pts[i - 1][0] + (pts[i][0] - pts[i - 1][0]) * k, y: pts[i - 1][1] + (pts[i][1] - pts[i - 1][1]) * k}
        }
        rest -= l
    }
    return {x: pts[0][0], y: pts[0][1]}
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

// Zoom qui fait tenir toute la carte dans la fenêtre.
function fitZoom(contentWidth, contentHeight, viewWidth, viewHeight, min, max) {
    if (!(contentWidth > 0 && contentHeight > 0)) return 1
    return Math.max(min, Math.min(max, Math.min(viewWidth / contentWidth, viewHeight / contentHeight)))
}

// ---------------------------------------------------------------------------------------------------
// Une carte par couloir (Couloirs § 10). La carte d'un couloir reprend la description du groupe
// (nœuds, bandes, liens) et remplace son nœud « Sortie » par des renvois :
// - à gauche, la source (couloir de source) ou les couloirs qui arrivent (bus, sortie), un renvoi chacun ;
// - à droite, un renvoi par couloir de destination, et les sorties physiques.
const ioKinds = ["source", "arrival", "entry", "send", "physical"]
function isIo(node) { return ioKinds.includes(node?.kind) }

function laneMap(lanes, laneId, opts) {
    const lane = lanes.find(l => l.id === laneId)
    if (!lane || lane.kind === "band") return null
    const g = describeGroup(lanes, lane, opts)
    const outId = lane.id + "#out"
    const outEdge = g.edges.find(e => e.target === outId)
    const entryEdges = g.edges.filter(e => e.source === lane.id)
    const edges = g.edges.filter(e => e !== outEdge && e.source !== lane.id)
    const byId = new Map(lanes.map(l => [l.id, l]))
    const inputs = []
    if (lane.kind === "source")
        inputs.push({id: lane.id + "#src", kind: "source", owner: lane.id, name: lane.name || lane.id})
    else
        for (const sender of lanes.filter(l => l.kind !== "band"))
            for (const d of sender.destinations || [])
                if (d.kind === "lane" && d.laneId === lane.id)
                    inputs.push({id: lane.id + "#from#" + sender.id, kind: "arrival", owner: lane.id, lane: sender.id, senderKind: sender.kind,
                                 name: sender.name || sender.id, channelMap: d.channelMap, mute: d.mute === true, levelDb: d.levelDb ?? 0})
    if (!inputs.length)
        inputs.push({id: lane.id + "#entry", kind: "entry", owner: lane.id, name: lane.name || lane.id})
    // Les renvois se raccordent en trait plein (pointillé si l'envoi est muet) ; la pastille des étapes
    // cachées reste sur un seul lien.
    const direct = outEdge && outEdge.source === lane.id
    if (!direct)
        inputs.forEach((input, i) => {
            for (const e of entryEdges)
                edges.push(Object.assign({}, e, {id: input.id + ":out→" + e.target + ":" + e.targetHandle, source: input.id, sourceHandle: "out",
                                                 kind: input.mute ? "mute" : "chain", skipped: i === 0 ? e.skipped : [], absent: i === 0 ? e.absent : []}))
        })
    const outputs = []
    for (const d of lane.destinations || []) {
        if (d.kind === "lane")
            outputs.push({id: lane.id + "#to#" + d.laneId, kind: "send", owner: lane.id, target: d.laneId,
                          channelMap: d.channelMap, name: byId.get(d.laneId)?.name || d.laneId, targetKind: byId.get(d.laneId)?.kind || "",
                          mute: d.mute === true, levelDb: d.levelDb ?? 0})
    }
    const physical = (lane.destinations || []).filter(d => d.kind === "physical")
    if (physical.length || !outputs.length)
        outputs.push({id: lane.id + "#phys", kind: "physical", owner: lane.id, destinations: physical})
    if (outEdge)
        outputs.forEach((o, i) => {
            // Couloir sans étape (bus vide) : chaque arrivée rejoint directement chaque envoi.
            for (const input of direct ? inputs : [null]) {
                const source = input ? input.id : outEdge.source, sourceHandle = input ? "out" : outEdge.sourceHandle
                edges.push(Object.assign({}, outEdge, {id: source + ":" + sourceHandle + "→" + o.id + ":in", source, sourceHandle,
                    target: o.id, targetHandle: "in", kind: o.mute || input?.mute ? "mute" : "chain",
                    skipped: i === 0 && (!input || input === inputs[0]) ? outEdge.skipped : [],
                    absent: i === 0 && (!input || input === inputs[0]) ? outEdge.absent : []}))
            }
        })
    const nodes = g.nodes.filter(n => n.id !== outId).concat(inputs, outputs)
    return {id: lane.id, lane, kind: lane.kind, name: g.name, nodes, bands: g.bands, edges, inputs, outputs,
            hiddenCount: g.hiddenCount, muted: g.muted, solo: g.solo}
}

// Disposition d'une carte : par défaut la chaîne de gauche à droite sans retour à la ligne (la carte n'a
// pas de largeur imposée), les entrées en colonne à gauche, les renvois en colonne à droite ; puis les
// positions enregistrées (saved : {idDuNœud: {x, y}}). Indépendante du zoom et de la fenêtre.
// Rend {positions, frames, width, height}.
// arrangeWidth : largeur de rangement (« Ranger automatiquement ») ; sans elle, une seule rangée.
function mapLayout(map, m, saved, arrangeWidth) {
    const chain = {id: map.id, nodes: map.nodes.filter(n => !isIo(n)), bands: map.bands}
    const io = {w: m.outputWidth, h: m.outputHeight}
    const ioColumns = 2 * (io.w + 2 * m.nodeGap)
    const body = layoutGroup(chain, arrangeWidth > 0 ? Math.max(m.nodeWidth, arrangeWidth - ioColumns) : Number.MAX_SAFE_INTEGER, m)
    const positions = {}
    // Les renvois sont centrés sur la poignée d'entrée de la première rangée (milieu de l'en-tête des cartes).
    const top = m.nodeHeaderHeight / 2 - io.h / 2
    const dx = io.w + 2 * m.nodeGap
    for (const id in body.positions) {
        const p = body.positions[id]
        positions[id] = {x: p.x + dx, y: p.y, w: p.w, h: p.h}
    }
    map.inputs.forEach((n, i) => { positions[n.id] = {x: 0, y: top + i * (io.h + m.ioGap), w: io.w, h: io.h} })
    const right = body.width + dx + 2 * m.nodeGap
    map.outputs.forEach((n, i) => { positions[n.id] = {x: right, y: top + i * (io.h + m.ioGap), w: io.w, h: io.h} })
    // Rien au-dessus de l'origine : la colonne d'entrées peut déborder vers le haut.
    let minY = 0
    for (const id in positions) minY = Math.min(minY, positions[id].y)
    for (const id in positions) positions[id].y -= minY
    const defaults = {}
    for (const id in positions) defaults[id] = Object.assign({}, positions[id])
    for (const id in saved || {}) {
        const p = saved[id]
        if (positions[id] && Number.isFinite(p?.x) && Number.isFinite(p?.y))
            positions[id] = Object.assign({}, positions[id], {x: Math.max(0, p.x), y: Math.max(0, p.y)})
    }
    // Un bloc mobile, une poignée par destination. Reprendre le premier renvoi des anciennes cartes.
    let routing = null
    if (map.outputs[0]?.kind === "send") {
        const first = positions[map.outputs[0].id]
        const anchor = saved?.["#routing"]
        const x = Number.isFinite(anchor?.x) ? Math.max(0, anchor.x) : first.x
        const y = Number.isFinite(anchor?.y) ? Math.max(0, anchor.y) : first.y
        routing = {x, y, w: m.nodeWidth, h: m.nodeHeaderHeight + map.outputs.length * io.h}
        map.outputs.forEach((n, i) => {
            positions[n.id] = {x, y: y + m.nodeHeaderHeight + i * io.h, w: routing.w, h: io.h}
        })
    }
    // Cadres de bande : ils épousent leurs nœuds et leurs sous-bandes, des plus profondes aux moins profondes.
    // Une bande vide suit son répartiteur.
    const frames = {}
    const bands = map.bands.slice().sort((a, b) => b.depth - a.depth)
    for (const band of bands) {
        const boxes = map.nodes.filter(n => n.band === band.id && positions[n.id]).map(n => positions[n.id])
            .concat(map.bands.filter(b => b.parent === band.id && frames[b.id]).map(b => frames[b.id]))
        const base = body.frames[band.id]
        if (!boxes.length) {
            const split = positions[band.splitter], origin = defaults[band.splitter]
            frames[band.id] = base && split && origin ? {x: base.x + dx + split.x - origin.x, y: base.y - minY + split.y - origin.y, w: base.w, h: base.h}
                                                      : {x: 0, y: 0, w: 0, h: 0}
            continue
        }
        let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity
        for (const b of boxes) { x0 = Math.min(x0, b.x); y0 = Math.min(y0, b.y); x1 = Math.max(x1, b.x + b.w); y1 = Math.max(y1, b.y + b.h) }
        const w = Math.max(x1 - x0, m.nodeWidth)
        frames[band.id] = {x: x0 - m.bandPadding, y: y0 - m.bandPadding - m.bandTabHeight / 2, w: w + 2 * m.bandPadding,
                           h: y1 - y0 + 2 * m.bandPadding + m.bandTabHeight / 2}
    }
    let width = 0, height = 0
    for (const id in positions) { width = Math.max(width, positions[id].x + positions[id].w); height = Math.max(height, positions[id].y + positions[id].h) }
    for (const id in frames) { width = Math.max(width, frames[id].x + frames[id].w); height = Math.max(height, frames[id].y + frames[id].h) }
    return {positions, frames, width, height, defaults, routing, ports: (saved || {})["#ports"] || {}}
}

// Poignée d'un nœud de la carte : les renvois ont leurs poignées au milieu de leur hauteur.
function portPoint(node, box, handle, m) {
    if (isIo(node)) return handle === "in" ? {x: box.x, y: box.y + box.h / 2, side: "left"} : {x: box.x + box.w, y: box.y + box.h / 2, side: "right"}
    return handlePoint(node, box, handle, m)
}

// « Ranger automatiquement » : disposition en colonnes et en lignes, sans limite de taille.
// Colonne = plus long chemin depuis les entrées ; ligne = 0 pour la chaîne principale, une ligne par bande
// (bandes imbriquées sous leur parent) ; blocs d'une même case empilés. Les écarts laissent la place aux
// cadres de bande et aux liens : la chaîne reste droite, les bandes sont parallèles entre leur répartiteur
// et leur somme, et aucun lien ne passe sous un bloc. Rend {nœud: {x, y}}.
function arrangeLayout(map, m) {
    const ids = map.nodes.map(n => n.id)
    const preds = new Map(ids.map(id => [id, []]))
    for (const e of map.edges) if (preds.has(e.target) && preds.has(e.source)) preds.get(e.target).push(e.source)
    const layer = new Map()
    const depthOf = (id, seen) => {
        if (layer.has(id)) return layer.get(id)
        if (seen.has(id)) return 0
        seen.add(id)
        const l = preds.get(id).reduce((a, p) => Math.max(a, depthOf(p, seen) + 1), 0)
        layer.set(id, l)
        return l
    }
    for (const id of ids) depthOf(id, new Set())
    // Les sorties ferment la dernière colonne.
    const last = Math.max(0, ...[...layer.values()])
    for (const n of map.outputs) layer.set(n.id, Math.max(layer.get(n.id) ?? 0, last))
    // Lignes : bandes dans l'ordre, chaque bande suivie de ses bandes imbriquées.
    const children = {}
    for (const b of map.bands) (children[b.parent ?? ""] = children[b.parent ?? ""] || []).push(b)
    const rowOf = {"": 0}
    let next = 1
    const walk = parent => { for (const b of children[parent] || []) { rowOf[b.id] = next++; walk(b.id) } }
    walk("")
    for (const b of map.bands) if (rowOf[b.id] === undefined) rowOf[b.id] = next++
    const cells = new Map()
    for (const n of map.nodes) {
        const key = layer.get(n.id) + "/" + (rowOf[n.band ?? ""] ?? 0)
        if (!cells.has(key)) cells.set(key, [])
        cells.get(key).push(n)
    }
    const colW = [], rowH = []
    for (const [key, list] of cells) {
        const [c, r] = key.split("/").map(Number)
        const sizes = list.map(n => isIo(n) ? {w: m.outputWidth, h: m.outputHeight} : nodeSize(n, m))
        colW[c] = Math.max(colW[c] || 0, ...sizes.map(s => s.w))
        rowH[r] = Math.max(rowH[r] || 0, sizes.reduce((a, s) => a + s.h, 0) + (list.length - 1) * m.ioGap)
    }
    const colGap = 3 * m.nodeGap + 2 * m.bandPadding
    const rowGap = 2 * m.rowGap + m.bandTabHeight + 2 * m.bandPadding
    const colX = [], rowY = []
    for (let c = 0, x = 0; c < colW.length; c++) { colX[c] = x; x += (colW[c] || 0) + (colW[c] ? colGap : 0) }
    for (let r = 0, y = 0; r < rowH.length; r++) { rowY[r] = y; y += (rowH[r] || 0) + (rowH[r] ? rowGap : 0) }
    const result = {}
    for (const [key, list] of cells) {
        const [c, r] = key.split("/").map(Number)
        let y = rowY[r] + (r > 0 ? m.bandTabHeight / 2 + m.bandPadding : 0)
        for (const n of list) {
            const size = isIo(n) ? {w: m.outputWidth, h: m.outputHeight} : nodeSize(n, m)
            result[n.id] = {x: colX[c], y}
            y += size.h + m.ioGap
        }
    }
    if (map.outputs[0]?.kind === "send") result["#routing"] = result[map.outputs[0].id]
    return result
}

// Côtés d'un lien sortie → entrée selon la position relative des deux blocs, recalculés à chaque
// affichage (jamais enregistrés) : cible à droite, en dessous, au-dessus ou à gauche. Les poignées
// de bande (répartiteur, somme) restent fixes : leur ordre porte le numéro de la bande.
function linkSides(sb, tb, m) {
    const clear = 2 * m.linkStub
    if (tb.x >= sb.x + sb.w + clear) return ["right", "left"]
    if (tb.y >= sb.y + sb.h + clear) return ["bottom", "top"]
    if (tb.y + tb.h <= sb.y - clear) return ["top", "bottom"]
    if (tb.x + tb.w <= sb.x - clear) return ["left", "right"]
    return ["right", "left"]
}
// Poignée sur un côté donné : entrée/sortie au milieu du côté (en-tête pour les côtés gauche et droit),
// poignées de bande réparties le long du côté dans l'ordre des bandes.
function endPoint(node, box, handle, side, m, at) {
    // Position choisie à la main le long du côté (fraction 0..1, posée par glisser).
    if (Number.isFinite(at)) {
        const t = Math.max(0, Math.min(1, at))
        if (side === "left" || side === "right") return {x: side === "left" ? box.x : box.x + box.w, y: box.y + t * box.h, side}
        return {x: box.x + t * box.w, y: side === "top" ? box.y : box.y + box.h, side}
    }
    if (handle === "in" || handle === "out") return sidePoint(node, box, side, m)
    const n = Number(String(handle).replace("band-", ""))
    const count = node.bandHandles?.length || 1
    if (side === "left" || side === "right")
        return {x: side === "left" ? box.x : box.x + box.w, y: box.y + m.handleInset + (n - 1) * m.handleSpacing, side}
    const step = Math.min(2 * m.handleSpacing, (box.w - 2 * m.handleInset) / Math.max(1, count - 1))
    return {x: box.x + box.w - m.handleInset - (count - n) * step, y: side === "top" ? box.y : box.y + box.h, side}
}
// Côtés automatiques d'un lien : entrée/sortie selon la position des blocs (linkSides) ; poignées de bande :
// répartiteur par le bas (par le haut si la cible est au-dessus), somme par la gauche (par le haut si la bande
// arrive d'au-dessus, par le bas si elle arrive d'en dessous).
function autoSides(edge, sb, tb, m) {
    const clear = 2 * m.linkStub
    const plain = linkSides(sb, tb, m)
    const from = edge.sourceHandle === "out" ? plain[0] : (tb.y + tb.h <= sb.y - clear ? "top" : "bottom")
    let to = plain[1]
    if (edge.targetHandle !== "in")
        to = sb.y + sb.h <= tb.y - clear ? "top" : sb.y >= tb.y + tb.h + clear ? "bottom" : "left"
    return [from, to]
}
// Point d'attache lâché en (x, y) dans un bloc de taille (w, h) : côté le plus proche et position calée
// sur le quart, le milieu ou les trois quarts du côté.
function snapPort(x, y, w, h) {
    const d = {left: x, right: w - x, top: y, bottom: h - y}
    const side = Object.keys(d).reduce((a, b) => d[b] < d[a] ? b : a)
    const raw = side === "left" || side === "right" ? y / Math.max(1, h) : x / Math.max(1, w)
    const at = Math.max(1, Math.min(3, Math.round(raw * 4))) / 4
    return {side, at}
}
function linkKey(edge) { return edge.source + ":" + edge.sourceHandle + ">" + edge.target + ":" + edge.targetHandle }
function sidePoint(node, box, side, m) {
    const midY = isIo(node) ? box.y + box.h / 2 : box.y + Math.min(box.h, m.nodeHeaderHeight) / 2
    if (side === "left") return {x: box.x, y: midY, side}
    if (side === "right") return {x: box.x + box.w, y: midY, side}
    return {x: box.x + box.w / 2, y: side === "top" ? box.y : box.y + box.h, side}
}

// Liens d'une carte avec leur tracé et leur point milieu.
function mapLinks(map, layout, m) {
    const nodes = new Map(map.nodes.map(n => [n.id, n]))
    const result = []
    for (const edge of map.edges) {
        const sb = layout.positions[edge.source], tb = layout.positions[edge.target]
        if (!sb || !tb) continue
        // Côtés choisis à la main (menu du lien), sinon automatiques.
        const chosen = layout.ports?.[linkKey(edge)] || {}
        const auto = autoSides(edge, sb, tb, m)
        const src = nodes.get(edge.source), tgt = nodes.get(edge.target)
        const a = endPoint(src, sb, edge.sourceHandle, chosen.from || auto[0], m, chosen.from ? chosen.fromAt : undefined)
        const b = endPoint(tgt, tb, edge.targetHandle, chosen.to || auto[1], m, chosen.to ? chosen.toAt : undefined)
        let pts = routePoints(a, b, m)
        let middle = midPoint(pts)
        // Chaque bande vide traverse son propre cadre, même quand les câbles se superposent.
        const frame = layout.frames?.[edge.owner]
        if (frame && src?.kind === "splitter" && tgt?.kind === "sum") {
            middle = {x: frame.x + frame.w / 2, y: frame.y + (frame.h + m.bandTabHeight / 2) / 2}
            const first = routePoints(a, {x: middle.x, y: middle.y, side: "top"}, m)
            const second = routePoints({x: middle.x, y: middle.y, side: "bottom"}, b, m)
            pts = first.concat(second.slice(1))
        }
        result.push(Object.assign({}, edge, {key: linkKey(edge), path: svgRounded(pts, m.linkRadius), from: a, to: b, mid: middle}))
    }
    return result
}

// Choix du menu « Insérer ici » d'un lien (Couloirs § 10.5), pour le couloir qui porte le lien :
// - here : étapes cachées que le lien traverse (on peut les faire apparaître) ;
// - elsewhere : autres étapes cachées de ce couloir, avec l'étape affichée qu'elles précèdent ;
// - library : traitements insérables, avec la position « after » choisie dans l'intervalle du lien
//   (la plus tardive acceptée par le moteur), ou la raison qui l'empêche.
function insertionChoices(lanes, edge, opts) {
    const owner = lanes.find(l => l.id === edge.owner)
    if (!owner) return {here: [], elsewhere: [], insertHere: [], insertElsewhere: [], library: [], spectrumPoint: null, spectrumReason: "afterStep"}
    const steps = owner.steps || []
    const anchor = id => id.startsWith(owner.id+"@") ? id.slice(owner.id.length+1).replace(/#(note|beat)$/, "") : id
    const from = steps.findIndex(s => s.id === anchor(edge.source))
    let to = edge.target.startsWith(owner.id+"@") ? from+1 : steps.findIndex(s => s.id === edge.target)
    if (to < 0) to = steps.length
    const skipped = new Set(edge.skipped || [])
    const here = steps.filter(s => skipped.has(s.id))
    // Étages absents : ceux que ce lien traverse s'insèrent ici, les autres à leur place fixe.
    const absentIds = new Set(edge.absent || [])
    const insertHere = steps.filter(s => absentIds.has(s.id))
    const insertElsewhere = steps.filter(s => isAbsent(s) && !absentIds.has(s.id))
    const elsewhere = []
    steps.forEach((s, i) => {
        if (skipped.has(s.id) || isAbsent(s) || !isHidden(opts?.hidden, owner.id, s, opts)) return
        const next = steps.slice(i + 1).find(n => !isAbsent(n) && !isHidden(opts?.hidden, owner.id, n, opts))
        elsewhere.push({step: s, before: next?.id ?? null})
    })
    const candidates = [from >= 0 ? steps[from].id : null].concat(steps.slice(from + 1, to).map(s => s.id))
    const library = (owner.library || []).map(entry => {
        const allowed = entry.after || []
        let after
        for (const c of candidates) if (allowed.includes(c)) after = c
        return {entry, after, reason: entry.reason || (after === undefined ? "notHere" : "")}
    })
    // La sortie du répartiteur appartient à la bande, avant même sa première étape.
    const after = steps[from]
    const spectrumPoint = after?.type === "splitter" || isAbsent(after || {}) ? null : owner.id+"@"+(after?.id || "entry")
    return {owner: owner.id, candidates, here, elsewhere, insertHere, insertElsewhere, library, spectrumPoint,
            spectrumReason: spectrumPoint ? "" : (after?.type === "splitter" ? "inBand" : "afterStep")}
}

// Compte d'étapes d'un couloir (bandes comprises), hors répartiteurs et sommes : « n actives · n contournées ».
function stepCounts(lanes, laneId) {
    const byId = new Map(lanes.map(l => [l.id, l]))
    let active = 0, bypassed = 0, guard = 0
    function visit(lane) {
        if (!lane || guard++ > 64) return
        for (const s of lane.steps || []) {
            if (s.type === "splitter") (s.bands || []).forEach(b => visit(byId.get(b.laneId)))
            if (s.type === "splitter" || s.type === "sum" || isAbsent(s)) continue
            if (s.bypass === true) ++bypassed
            else ++active
        }
    }
    visit(byId.get(laneId))
    return {active, bypassed}
}

// Répartir les cadres par rôle. Les transits successifs occupent des colonnes distinctes.
// Les positions manuelles restent locales et ne changent jamais les destinations.
function sessionLayout(lanes, sizes, gap, saved) {
    const columns = new Map(), upstream = new Map()
    for (const lane of lanes) {
        for (const d of lane.destinations || []) {
            if (d.kind !== "lane") continue
            if (!upstream.has(d.laneId)) upstream.set(d.laneId, [])
            upstream.get(d.laneId).push(lane)
        }
    }
    function depth(lane) {
        if (columns.has(lane.id)) return columns.get(lane.id)
        columns.set(lane.id, 0)
        if (lane.kind === "bus") {
            const parents = upstream.get(lane.id) || []
            columns.set(lane.id, 1 + Math.max(0, ...parents.map(depth)))
        }
        return columns.get(lane.id)
    }
    const last = 1 + Math.max(0, ...lanes.map(depth))
    const widths = [], heights = [], result = {}
    lanes.forEach((lane, i) => {
        const c = lane.kind === "output" ? last : depth(lane)
        columns.set(lane.id, c)
        widths[c] = Math.max(widths[c] || 0, sizes[i]?.w || 0)
    })
    lanes.forEach((lane, i) => {
        const c = columns.get(lane.id)
        const x = widths.slice(0, c).reduce((a, w) => a + w + gap, 0)
        result[lane.id] = saved[lane.id] || {x, y: heights[c] || 0}
        heights[c] = (heights[c] || 0) + (sizes[i]?.h || 0) + gap
    })
    return result
}

// Liens qui portent un point d'insertion : la chaîne du couloir, plus le premier lien vers les envois (fin
// de chaîne) et, pour un bus ou une sortie, le premier lien depuis les arrivées (début de chaîne). Les
// liens dupliqués vers les autres renvois n'en portent pas.
function insertionLinks(map, links) {
    const nodes = new Map(map.nodes.map(n => [n.id, n]))
    return links.filter(l => {
        const s = nodes.get(l.source), t = nodes.get(l.target)
        if (isIo(s) && isIo(t)) return s.id === map.inputs[0]?.id && t.id === map.outputs[0]?.id
        if (isIo(t)) return t.id === map.outputs[0]?.id
        if (isIo(s)) return s.id === map.inputs[0]?.id
        return true
    })
}
