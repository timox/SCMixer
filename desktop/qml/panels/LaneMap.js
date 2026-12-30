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
const kindOrder = {source: 0, entry: 0, bus: 1, output: 2, exit: 2}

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

// Liste complète reçue après la relecture de certains couloirs : ceux-ci gardent leur révision la plus récente, retrait
// compris. À révision égale, les champs calculés (destinations proposées) ne disent pas quelle lecture est la dernière :
// la liste complète l'emporte et « ordered » vaut false, une nouvelle lecture les départage.
function keepReread(list, lanes, ids) {
    let next = list, ordered = true
    for (const id of ids) {
        const lane = lanes.find(l => l.id === id), read = list.find(l => l.id === id)
        if (!lane) next = removeLane(next, id).lanes
        else if (read?.revision !== lane.revision) next = mergeLane(next, lane).lanes
        else if (JSON.stringify(read) !== JSON.stringify(lane)) ordered = false
    }
    return {lanes: next, ordered}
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

// Les destinations proposées à tous les couloirs dépendent des transits : un transit créé, retiré, élargi ou
// réacheminé (boucles) demande de relire l'ensemble.
function targetsChanged(previous, lane) {
    if ((lane || previous)?.kind !== "bus") return false
    return !previous || !lane || previous.width !== lane.width
        || JSON.stringify(previous.destinations) !== JSON.stringify(lane.destinations)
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
        for (const kind of ["note", "beat", "pad"]) {
            if (kind === "beat" ? opts?.beatPoint !== point : !(kind === "pad" ? opts?.pads : opts?.notes)?.[point]) continue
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
    if (isBar(node)) return {w: barWidth(m), h: m.nodeHeaderHeight}
    if (node.kind === "bypassed") return {w: m.pillWidth, h: m.pillHeight}
    if (node.kind === "output") return {w: m.outputWidth, h: m.outputHeight}
    if (!m.compact && !node.step?.bypass && ["scmixer.digitalFilter","scmixer.maximizer"].includes(node.step?.effectId))
        return {w: Math.max(m.nodeWidth, 396), h: Math.max(m.nodeHeight, m.nodeHeaderHeight + 168 + (node.step.channels || node.step.routedWidth > 2 ? 24 : 0))}
    if (node.kind === "spectrum" && !m.compact) {
        const fields = m.spectrumFields?.[node.point]
        const extra = Array.isArray(fields) ? Math.max(0, Math.ceil(fields.length / 2) - 1) : 0
        return {w: m.nodeWidth, h: m.nodeHeight + extra * (m.fieldRowHeight || 0)}
    }
    return {w: m.nodeWidth, h: m.compact ? m.nodeHeaderHeight : m.nodeHeight}
}
// Répartiteur et somme : barres verticales qui couvrent leurs bandes, une poignée par bande à hauteur de sa rangée.
function isBar(node) { return node?.kind === "splitter" || node?.kind === "sum" }
function barWidth(m) { return m.barWidth || 22 }
// Écart entre deux blocs d'une rangée : place pour un coude et quelques pistes de liens.
function blockGap(m) { return 2 * m.nodeGap }

// Rangement par blocs (carte d'un couloir) : la chaîne de gauche à droite sur une rangée ; un répartiteur ouvre
// une rangée par bande (la bande 1 sur la ligne de la chaîne, les suivantes dessous), fermée par la somme ;
// les bandes imbriquées se rangent de même dans leur bande. Aucune limite de taille. Rend, relatifs à l'origine
// du corps : {positions:{id:{x,y,w,h}}, frames:{bandeId:{x,y,w,h}}, mids:{barreId:[y…]}, width, height, line}
// où line est l'ordonnée de la ligne de la chaîne principale (milieu des en-têtes).
function blockLayout(map, m) {
    const H = m.nodeHeaderHeight, gap = blockGap(m)
    const positions = {}, frames = {}, mids = {}
    const owned = {}
    for (const n of map.nodes) {
        if (isIo(n)) continue
        const key = n.band ?? map.id
        ;(owned[key] = owned[key] || []).push(n)
    }
    const bandsOf = {}
    for (const b of map.bands) (bandsOf[b.splitter] = bandsOf[b.splitter] || []).push(b)
    for (const id in bandsOf) bandsOf[id].sort((p, q) => p.number - q.number)
    // Hauteur dont les cadres de bandes imbriquées dépassent au-dessus de la rangée d'un couloir (la première bande
    // d'un répartiteur est sur la ligne du couloir, son cadre dépasse au-dessus).
    function rise(owner) {
        let r = 0
        for (const node of owned[owner] || [])
            if (node.kind === "splitter" && (bandsOf[node.id] || []).length)
                r = Math.max(r, m.bandPadding + m.bandTabHeight / 2 + rise(bandsOf[node.id][0].id))
        return r
    }
    // Chaîne d'un couloir posée à partir de (x, top) ; rend {right, bottom} (right : bord droit du dernier bloc).
    function chain(owner, x, top) {
        let right = x, bottom = top + H, cursor = x
        const list = owned[owner] || []
        for (const node of list) {
            // Une somme se place avec son répartiteur ; si celui-ci est masqué, elle prend place dans la chaîne.
            if (node.kind === "sum" && list.some(n => n.id === node.step?.splitterId)) continue
            if (node.kind === "sum") {
                positions[node.id] = {x: cursor, y: top, w: barWidth(m), h: H}
                mids[node.id] = [top + H / 2]
                right = cursor + barWidth(m)
                cursor = right + gap
                continue
            }
            if (node.kind !== "splitter") {
                const size = nodeSize(node, m)
                const y = top + Math.max(0, (H - Math.min(size.h, H)) / 2)
                positions[node.id] = {x: cursor, y, w: size.w, h: size.h}
                right = cursor + size.w
                bottom = Math.max(bottom, y + size.h)
                cursor = right + gap
                continue
            }
            const subs = bandsOf[node.id] || []
            const inner = cursor + barWidth(m) + gap
            let rowTop = top, end = inner + Math.max(m.pillWidth, m.nodeWidth / 2)
            const rows = []
            subs.forEach((band, i) => {
                const above = rise(band.id)
                if (i > 0) rowTop += above
                const r = chain(band.id, inner + m.bandPadding, rowTop)
                rows.push({band, top: rowTop, bottom: r.bottom, above})
                end = Math.max(end, r.right + m.bandPadding)
                rowTop = r.bottom + 2 * m.bandPadding + m.bandTabHeight / 2 + m.bandGap
            })
            for (const r of rows)
                frames[r.band.id] = {x: inner, y: r.top - m.bandPadding - m.bandTabHeight / 2 - r.above, w: end - inner,
                                     h: r.bottom - r.top + r.above + 2 * m.bandPadding + m.bandTabHeight / 2}
            const ys = rows.length ? rows.map(r => r.top + H / 2) : [top + H / 2]
            const barTop = ys[0] - H / 2, barH = ys[ys.length - 1] - ys[0] + H
            positions[node.id] = {x: cursor, y: barTop, w: barWidth(m), h: barH}
            mids[node.id] = ys
            const sum = list.find(n => n.kind === "sum" && n.step?.splitterId === node.id)
            const sumX = end + gap
            if (sum) {
                positions[sum.id] = {x: sumX, y: barTop, w: barWidth(m), h: barH}
                mids[sum.id] = ys
            }
            for (const r of rows) bottom = Math.max(bottom, r.bottom + m.bandPadding)
            right = (sum ? sumX : end) + (sum ? barWidth(m) : 0)
            cursor = right + gap
        }
        return {right, bottom}
    }
    const body = chain(map.id, 0, 0)
    let width = body.right, height = 0
    for (const id in positions) { width = Math.max(width, positions[id].x + positions[id].w); height = Math.max(height, positions[id].y + positions[id].h) }
    for (const id in frames) { width = Math.max(width, frames[id].x + frames[id].w); height = Math.max(height, frames[id].y + frames[id].h) }
    let minY = 0
    for (const id in frames) minY = Math.min(minY, frames[id].y)
    return {positions, frames, mids, width, height, top: minY, line: H / 2}
}

// Poignées en coordonnées du corps de groupe.
function handlePoint(node, box, handle, m) {
    if (handle === "in") return {x: box.x, y: box.y + Math.min(box.h, m.nodeHeaderHeight) / 2, side: "left"}
    if (handle === "out") return {x: box.x + box.w, y: box.y + Math.min(box.h, m.nodeHeaderHeight) / 2, side: "right"}
    const n = Number(String(handle).replace("band-", ""))
    const count = node.bandHandles?.length || 1
    // Barre : poignée de la bande à hauteur de sa rangée (bord droit du répartiteur, bord gauche de la somme).
    if (Array.isArray(box.mids) && box.mids[n - 1] !== undefined)
        return node.kind === "splitter" ? {x: box.x + box.w, y: box.mids[n - 1], side: "right"} : {x: box.x, y: box.mids[n - 1], side: "left"}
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
const ioKinds = ["source", "arrival", "entry", "send", "physical", "exit", "disconnected"]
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
    // Arrivées et renvois dans l'ordre de la vue d'ensemble (couloir relié le plus haut en premier) : les liens
    // entre couloirs ne se croisent pas à l'entrée des cadres.
    const order = sessionOrder(lanes)
    const senders = lanes.filter(l => l.kind !== "band").map((l, i) => ({l, i}))
        .sort((p, q) => sessionRank(order, p.l.id) - sessionRank(order, q.l.id) || p.i - q.i).map(x => x.l)
    if (["source", "entry"].includes(lane.kind))
        inputs.push({id: lane.id + "#src", kind: "source", owner: lane.id, name: lane.name || lane.id})
    else
        for (const sender of senders)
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
    const sends = (lane.destinations || []).map((d, i) => ({d, i}))
        .sort((p, q) => (p.d.kind === "lane" && q.d.kind === "lane" ? sessionRank(order, p.d.laneId) - sessionRank(order, q.d.laneId) : 0) || p.i - q.i)
        .map(x => x.d)
    for (const d of sends) {
        if (d.kind === "lane")
            outputs.push({id: lane.id + "#to#" + d.laneId, kind: "send", owner: lane.id, target: d.laneId,
                          channelMap: d.channelMap, name: byId.get(d.laneId)?.name || d.laneId, targetKind: byId.get(d.laneId)?.kind || "",
                          mute: d.mute === true, levelDb: d.levelDb ?? 0})
    }
    const physical = (lane.destinations || []).filter(d => d.kind === "physical")
    if (lane.kind === "exit")
        outputs.push({id: lane.id + "#exit", kind: "exit", owner: lane.id, name: lane.name, width: lane.width, firstChannel: lane.firstChannel})
    else if (physical.length || lane.kind === "output")
        outputs.push({id: lane.id + "#phys", kind: "physical", owner: lane.id, destinations: physical})
    else if (!outputs.length)
        outputs.push({id: lane.id + "#disconnected", kind: "disconnected", owner: lane.id, destinations: []})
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

// Disposition d'une carte : par défaut le rangement par blocs (blockLayout), les entrées en colonne à gauche,
// les renvois en colonne à droite ; puis les positions enregistrées (saved : {idDuNœud: {x, y}}). Les barres
// (répartiteur, somme) gardent leur abscisse enregistrée et couvrent toujours les rangées de leurs bandes.
// Indépendante du zoom et de la fenêtre. Rend {positions, frames, width, height, defaults, routing, ports}.
function mapLayout(map, m, saved) {
    const io = {w: m.outputWidth, h: m.outputHeight}
    const gap = blockGap(m)
    const body = blockLayout(map, m)
    const dx = io.w + gap, dy = -body.top
    const positions = {}
    for (const id in body.positions) {
        const p = body.positions[id]
        positions[id] = {x: p.x + dx, y: p.y + dy, w: p.w, h: p.h}
    }
    const baseFrames = {}
    for (const id in body.frames) {
        const f = body.frames[id]
        baseFrames[id] = {x: f.x + dx, y: f.y + dy, w: f.w, h: f.h}
    }
    // Entrées et renvois centrés sur la ligne de la chaîne principale.
    const line = body.line + dy, top = line - io.h / 2
    map.inputs.forEach((n, i) => { positions[n.id] = {x: 0, y: top + i * (io.h + m.ioGap), w: io.w, h: io.h} })
    const right = body.width + dx + gap
    // Renvois groupés (bloc Routage) : la première ligne du bloc sur la ligne de la chaîne.
    const outTop = map.outputs[0]?.kind === "send" ? top - m.nodeHeaderHeight : top
    map.outputs.forEach((n, i) => { positions[n.id] = {x: right, y: outTop + i * (io.h + m.ioGap), w: io.w, h: io.h} })
    let minY = 0
    for (const id in positions) minY = Math.min(minY, positions[id].y)
    for (const id in positions) positions[id].y -= minY
    for (const id in baseFrames) baseFrames[id].y -= minY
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
        const y = Number.isFinite(anchor?.y) ? Math.max(0, anchor.y) : Math.max(0, first.y)
        routing = {x, y, w: m.nodeWidth, h: m.nodeHeaderHeight + map.outputs.length * io.h}
        map.outputs.forEach((n, i) => {
            positions[n.id] = {x, y: y + m.nodeHeaderHeight + i * io.h, w: routing.w, h: io.h}
        })
    }
    // Cadres de bande et barres, des plus profonds aux moins profonds : un cadre épouse ses nœuds, ses barres et
    // ses sous-bandes ; une barre couvre les rangées de ses bandes. Une bande vide suit sa barre de répartition.
    const frames = {}
    const bands = map.bands.slice()
    const depthOf = band => band.depth
    const maxDepth = Math.max(0, ...bands.map(depthOf))
    function barsAt(depth) {
        for (const n of map.nodes) {
            if (n.kind !== "splitter" || (n.depth ?? 0) !== depth) continue
            const subs = bands.filter(b => b.splitter === n.id).sort((p, q) => p.number - q.number)
            const own = positions[n.id]
            // Rangée d'une bande : en-tête de son bloc le plus haut (cadre pour une bande vide).
            const ys = subs.map(b => {
                const tops = map.nodes.filter(x => x.band === b.id && positions[x.id])
                    .map(x => isBar(x) ? positions[x.id].y : positions[x.id].y - Math.max(0, (m.nodeHeaderHeight - Math.min(positions[x.id].h, m.nodeHeaderHeight)) / 2))
                if (tops.length) return Math.min(...tops) + m.nodeHeaderHeight / 2
                const f = frames[b.id]
                return f ? f.y + m.bandTabHeight / 2 + m.bandPadding + m.nodeHeaderHeight / 2 : own.y + m.nodeHeaderHeight / 2
            })
            if (!ys.length) ys.push(own.y + m.nodeHeaderHeight / 2)
            // Les bandes déplacées à la main peuvent changer d'ordre vertical : bornes par minimum et maximum,
            // les poignées gardent l'ordre des bandes.
            const low = Math.min(...ys), high = Math.max(...ys)
            const barTop = low - m.nodeHeaderHeight / 2, barH = high - low + m.nodeHeaderHeight
            positions[n.id] = Object.assign({}, own, {y: barTop, h: barH, mids: ys})
            const sum = map.nodes.find(s => s.kind === "sum" && s.step?.splitterId === n.id)
            if (sum && positions[sum.id]) positions[sum.id] = Object.assign({}, positions[sum.id], {y: barTop, h: barH, mids: ys})
        }
    }
    function framesAt(depth) {
        for (const band of bands.filter(b => depthOf(b) === depth)) {
            const boxes = map.nodes.filter(n => n.band === band.id && positions[n.id] && !isBar(n)).map(n => positions[n.id])
                .concat(map.nodes.filter(n => n.band === band.id && isBar(n) && positions[n.id]).map(n => positions[n.id]))
                .concat(bands.filter(b => b.parent === band.id && frames[b.id]).map(b => frames[b.id]))
            const base = baseFrames[band.id]
            if (!boxes.length) {
                // Bande vide : son cadre suit la barre de répartition (décalage par rapport à la position par défaut).
                const split = positions[band.splitter], origin = defaults[band.splitter]
                frames[band.id] = base && split && origin ? {x: base.x + split.x - origin.x, y: base.y, w: base.w, h: base.h}
                                                          : {x: 0, y: 0, w: 0, h: 0}
                continue
            }
            let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity
            for (const b of boxes) { x0 = Math.min(x0, b.x); y0 = Math.min(y0, b.y); x1 = Math.max(x1, b.x + b.w); y1 = Math.max(y1, b.y + b.h) }
            // Sans déplacement à la main, le cadre garde sa largeur par défaut (les bandes d'un répartiteur alignées).
            const moved = map.nodes.some(n => n.band === band.id && !isBar(n) && defaults[n.id]
                                         && (positions[n.id].x !== defaults[n.id].x || positions[n.id].y !== defaults[n.id].y))
            const keep = base && !moved
            const left = Math.min(x0 - m.bandPadding, keep ? base.x : Infinity)
            const right = Math.max(x1 + m.bandPadding, keep ? base.x + base.w : -Infinity)
            frames[band.id] = {x: left, y: y0 - m.bandPadding - m.bandTabHeight / 2, w: right - left,
                               h: y1 - y0 + 2 * m.bandPadding + m.bandTabHeight / 2}
        }
    }
    for (let d = maxDepth; d >= 0; d--) {
        framesAt(d + 1)
        barsAt(d)
    }
    let width = 0, height = 0
    for (const id in positions) { width = Math.max(width, positions[id].x + positions[id].w); height = Math.max(height, positions[id].y + positions[id].h) }
    for (const id in frames) { width = Math.max(width, frames[id].x + frames[id].w); height = Math.max(height, frames[id].y + frames[id].h) }
    if (routing) { width = Math.max(width, routing.x + routing.w); height = Math.max(height, routing.y + routing.h) }
    return {positions, frames, width, height, defaults, routing, ports: (saved || {})["#ports"] || {}}
}

// Poignée d'un nœud de la carte : les renvois ont leurs poignées au milieu de leur hauteur.
function portPoint(node, box, handle, m) {
    if (isIo(node)) return handle === "in" ? {x: box.x, y: box.y + box.h / 2, side: "left"} : {x: box.x + box.w, y: box.y + box.h / 2, side: "right"}
    return handlePoint(node, box, handle, m)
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
// poignées de bande à hauteur de leur rangée sur une barre, sinon réparties le long du côté.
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
    if (Array.isArray(box.mids) && box.mids[n - 1] !== undefined && (side === "left" || side === "right"))
        return {x: side === "left" ? box.x : box.x + box.w, y: box.mids[n - 1], side}
    if (side === "left" || side === "right")
        return {x: side === "left" ? box.x : box.x + box.w, y: box.y + m.handleInset + (n - 1) * m.handleSpacing, side}
    const step = Math.min(2 * m.handleSpacing, (box.w - 2 * m.handleInset) / Math.max(1, count - 1))
    return {x: box.x + box.w - m.handleInset - (count - n) * step, y: side === "top" ? box.y : box.y + box.h, side}
}
// Côtés automatiques d'un lien : entrée/sortie selon la position des blocs (linkSides) ; poignées de bande :
// bord droit du répartiteur, bord gauche de la somme (barres).
function autoSides(edge, sb, tb, m) {
    const plain = linkSides(sb, tb, m)
    const from = edge.sourceHandle === "out" ? plain[0] : "right"
    const to = edge.targetHandle === "in" ? plain[1] : "left"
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

// ---------------------------------------------------------------------------------------------------
// Pistes de liens. Deux liens ne partagent jamais la même verticale dans un écart, sauf s'ils portent le
// même signal (même poignée de départ) : ils partagent alors un tronc. L'ordre des pistes d'un écart est
// choisi pour limiter les croisements. tracks : [{key, group, a:{x,y}, b:{x,y}, lo, hi}] où lo..hi est la
// plage d'abscisses libre pour la verticale ; rend {clé: abscisse}.
function trackSpacing(m) { return m.trackSpacing || 8 }
function verticalCrossings(order, xs, items, spans) {
    // Croisements entre la verticale de chaque groupe et les horizontales des autres groupes de l'écart.
    // spans : étendue verticale de chaque groupe, calculée une fois par écart.
    let count = 0
    for (const g of order) {
        const x = xs[g], span = spans[g]
        for (const it of items) {
            if (it.group === g) continue
            const ix = xs[it.group]
            // Horizontale d'arrivée (de x de sa verticale à b.x) et de départ (de a.x à sa verticale).
            if (x > Math.min(it.a.x, ix) + 0.5 && x < Math.max(it.a.x, ix) - 0.5
                && it.a.y > span.lo + 0.5 && it.a.y < span.hi - 0.5) count++
            if (x > Math.min(ix, it.b.x) + 0.5 && x < Math.max(ix, it.b.x) - 0.5
                && it.b.y > span.lo + 0.5 && it.b.y < span.hi - 0.5) count++
        }
    }
    return count
}
function assignTracks(items, m) {
    const result = {}
    const byGap = {}
    for (const it of items) (byGap[it.gap] = byGap[it.gap] || []).push(it)
    for (const gapKey in byGap) {
        const list = byGap[gapKey]
        const groups = [...new Set(list.map(it => it.group))]
        const lo = Math.max(...list.map(it => it.lo)), hi = Math.min(...list.map(it => it.hi))
        const room = Math.max(0, hi - lo)
        const spacing = Math.min(trackSpacing(m), room / Math.max(1, groups.length + 1))
        const center = (lo + hi) / 2
        const xsFor = order => {
            const xs = {}
            order.forEach((g, i) => { xs[g] = center + (i - (order.length - 1) / 2) * spacing })
            return xs
        }
        // Ordre initial : liens qui descendent le plus loin à gauche (ils se croisent moins), puis échanges locaux.
        const span = g => {
            const own = list.filter(it => it.group === g)
            return own.reduce((a, it) => a + (it.b.y - it.a.y), 0) / own.length
        }
        const spans = {}
        for (const it of list) {
            const sp = spans[it.group] = spans[it.group] || {lo: Infinity, hi: -Infinity}
            sp.lo = Math.min(sp.lo, it.a.y, it.b.y)
            sp.hi = Math.max(sp.hi, it.a.y, it.b.y)
        }
        let order = groups.slice().sort((p, q) => span(q) - span(p))
        let best = verticalCrossings(order, xsFor(order), list, spans)
        // Échanges de toutes les paires pour un petit écart, de voisins seulement au-delà : le coût reste
        // borné pendant le déplacement d'un cadre (recalcul à chaque position).
        const allPairs = order.length <= 12
        for (let pass = 0; pass < 4 && best > 0; pass++) {
            let improved = false
            for (let i = 0; i < order.length; i++)
                for (let j = i + 1; j < (allPairs ? order.length : Math.min(order.length, i + 2)); j++) {
                    const next = order.slice()
                    const t = next[i]; next[i] = next[j]; next[j] = t
                    const score = verticalCrossings(next, xsFor(next), list, spans)
                    if (score < best) { best = score; order = next; improved = true }
                }
            if (!improved) break
        }
        const xs = xsFor(order)
        for (const it of list) result[it.key] = xs[it.group]
    }
    return result
}

// Liens d'une carte avec leur tracé et leur point milieu.
function mapLinks(map, layout, m) {
    const nodes = new Map(map.nodes.map(n => [n.id, n]))
    const ends = []
    for (const edge of map.edges) {
        const sb = layout.positions[edge.source], tb = layout.positions[edge.target]
        if (!sb || !tb) continue
        // Côtés choisis à la main (menu du lien, point d'attache glissé), sinon automatiques.
        const chosen = layout.ports?.[linkKey(edge)] || {}
        const auto = autoSides(edge, sb, tb, m)
        const src = nodes.get(edge.source), tgt = nodes.get(edge.target)
        const a = endPoint(src, sb, edge.sourceHandle, chosen.from || auto[0], m, chosen.from ? chosen.fromAt : undefined)
        const b = endPoint(tgt, tb, edge.targetHandle, chosen.to || auto[1], m, chosen.to ? chosen.toAt : undefined)
        ends.push({edge, a, b, sb, tb})
    }
    // Liens « droite → gauche » vers l'avant avec un coude : une piste chacun dans l'écart devant la cible ;
    // ceux d'une même poignée de départ partagent la leur (tronc).
    const items = []
    for (const e of ends) {
        if (e.a.side !== "right" || e.b.side !== "left" || Math.abs(e.a.y - e.b.y) < 0.5) continue
        if (e.b.x - m.linkStub < e.a.x + m.linkStub) continue
        items.push({key: linkKey(e.edge), group: e.edge.source + ":" + e.edge.sourceHandle, gap: Math.round(e.b.x),
                    a: e.a, b: e.b, lo: e.a.x + m.linkStub, hi: e.b.x - m.linkStub})
    }
    // Les liens d'un même tronc gardent l'écart de leur cible la plus proche.
    const trunk = {}
    for (const it of items) trunk[it.group] = Math.min(trunk[it.group] ?? Infinity, it.b.x)
    for (const it of items) { it.gap = Math.round(trunk[it.group]); it.hi = trunk[it.group] - m.linkStub }
    const xs = assignTracks(items, m)
    const result = []
    for (const e of ends) {
        const key = linkKey(e.edge)
        let pts
        if (xs[key] !== undefined) pts = [[e.a.x, e.a.y], [xs[key], e.a.y], [xs[key], e.b.y], [e.b.x, e.b.y]]
        else pts = routePoints(e.a, e.b, m)
        result.push(Object.assign({}, e.edge, {key, path: svgRounded(pts, m.linkRadius), from: e.a, to: e.b, mid: midPoint(pts), points: pts}))
    }
    return result
}

// Choix du menu « Insérer ici » d'un lien (Couloirs § 10.5), pour le couloir qui porte le lien :
// - here : étapes cachées que le lien traverse (on peut les faire apparaître) ;
// - elsewhere : autres étapes cachées de ce couloir, avec l'étape affichée qu'elles précèdent ;
// - library : traitements insérables, avec la position « after » choisie dans l'intervalle du lien
//   (la plus tardive acceptée par le moteur), ou la raison qui l'empêche.
// One identity for the offered treatment, including native effect selection.
function sameOffer(a, b) {
    return a.type === b.type && a.stage === b.stage && a.variantId === b.variantId
        && a.mode === b.mode && a.selection === b.selection
}
function insertionChoices(lanes, edge, opts) {
    const owner = lanes.find(l => l.id === edge.owner)
    if (!owner) return {here: [], elsewhere: [], insertHere: [], insertElsewhere: [], library: [], spectrumPoint: null, spectrumReason: "afterStep"}
    const steps = owner.steps || []
    const anchor = id => id.startsWith(owner.id+"@") ? id.slice(owner.id.length+1).replace(/#(note|beat|pad)$/, "") : id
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

// ---------------------------------------------------------------------------------------------------
// Vue d'ensemble. Colonnes par rôle (sources, bus selon leur profondeur, sorties) ; dans une colonne, les couloirs
// sont rangés près des couloirs auxquels ils sont reliés (barycentre), ce qui limite les croisements.
function sessionColumns(lanes) {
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
            const parents = (upstream.get(lane.id) || []).filter(l => lanes.includes(l))
            columns.set(lane.id, parents.length ? 1 + Math.max(...parents.map(depth)) : 1)
        }
        return columns.get(lane.id)
    }
    const last = 1 + Math.max(0, ...lanes.map(depth))
    for (const lane of lanes) columns.set(lane.id, ["output", "exit"].includes(lane.kind) ? last : depth(lane))
    return columns
}
// Ordre de la vue d'ensemble : {id: {column, index}}. Stable : à égalité, l'ordre des couloirs est gardé.
function sessionOrder(lanes) {
    const roots = lanes.filter(l => l.kind !== "band")
    const columns = sessionColumns(roots)
    const ids = new Set(roots.map(l => l.id))
    const links = new Map(roots.map(l => [l.id, []]))
    for (const lane of roots)
        for (const d of lane.destinations || [])
            if (d.kind === "lane" && ids.has(d.laneId)) { links.get(lane.id).push(d.laneId); links.get(d.laneId).push(lane.id) }
    const count = 1 + Math.max(0, ...roots.map(l => columns.get(l.id)))
    // Colonnes construites sans fermeture sur un compteur de boucle (QV4-CLONEBLOCK).
    const groups = Array.from({length: count}, (_, c) => roots.filter(l => columns.get(l.id) === c).map(l => l.id))
    const index = new Map()
    groups.forEach(list => list.forEach((id, i) => index.set(id, i)))
    for (let pass = 0; pass < 4; pass++) {
        const order = pass % 2 ? groups.slice().reverse() : groups
        for (const list of order) {
            const center = id => {
                const n = links.get(id).filter(x => columns.get(x) !== columns.get(id))
                return n.length ? n.reduce((a, x) => a + index.get(x), 0) / n.length : index.get(id)
            }
            const keyed = list.map((id, i) => ({id, i, c: center(id)}))
            keyed.sort((p, q) => p.c - q.c || p.i - q.i)
            keyed.forEach((k, i) => { list[i] = k.id; index.set(k.id, i) })
        }
    }
    const result = {}
    for (const lane of roots) result[lane.id] = {column: columns.get(lane.id), index: index.get(lane.id)}
    return result
}
function sessionRank(order, id) { const o = order[id]; return o ? o.column * 10000 + o.index : Infinity }

// Positions d'une colonne au plus près des positions voulues, dans l'ordre donné et sans chevauchement. Les
// couloirs qui se gênent forment un groupe, centré sur la moyenne de leurs positions voulues : empiler vers le
// bas depuis la première ferait dériver toute la colonne à chaque passe. steps : hauteur et écart de chacun.
function settleColumn(wanted, steps) {
    const offsets = [], groups = []
    let offset = 0
    for (let i = 0; i < wanted.length; i++) {
        offsets.push(offset)
        let group = {sum: wanted[i] - offset, count: 1}
        while (groups.length && groups[groups.length - 1].sum / groups[groups.length - 1].count > group.sum / group.count) {
            const previous = groups.pop()
            group = {sum: previous.sum + group.sum, count: previous.count + group.count}
        }
        groups.push(group)
        offset += steps[i]
    }
    const tops = []
    for (const group of groups)
        for (let k = 0; k < group.count; k++) tops.push(group.sum / group.count + offsets[tops.length])
    return tops
}

// Disposition de la vue d'ensemble : colonnes par rôle, couloirs ordonnés (sessionOrder) et placés à hauteur
// des couloirs auxquels ils sont reliés ; les écarts entre colonnes s'élargissent selon le nombre de liens qui
// les traversent. Les positions manuelles restent locales et ne changent jamais les destinations.
function sessionLayout(lanes, sizes, gap, saved, spacing) {
    const order = sessionOrder(lanes)
    const columns = new Map(lanes.map(l => [l.id, order[l.id]?.column ?? 0]))
    const sizeOf = new Map(lanes.map((l, i) => [l.id, sizes[i] || {w: 0, h: 0}]))
    const count = 1 + Math.max(0, ...lanes.map(l => columns.get(l.id)))
    const widths = [], crossing = []
    for (const lane of lanes) {
        const c = columns.get(lane.id)
        widths[c] = Math.max(widths[c] || 0, sizeOf.get(lane.id).w)
        for (const d of lane.destinations || []) {
            if (d.kind !== "lane" || !columns.has(d.laneId)) continue
            const to = columns.get(d.laneId)
            for (let g = Math.min(c, to); g < Math.max(c, to); g++) crossing[g] = (crossing[g] || 0) + 1
        }
    }
    const track = spacing ?? 8
    const colX = []
    for (let c = 0, x = 0; c < count; c++) { colX[c] = x; x += (widths[c] || 0) + gap + (crossing[c] || 0) * track }
    const lists = Array.from({length: count}, (_, c) =>
        lanes.filter(l => columns.get(l.id) === c).sort((p, q) => order[p.id].index - order[q.id].index).map(l => l.id))
    const y = new Map()
    for (const list of lists) {
        let top = 0
        for (const id of list) { y.set(id, top); top += sizeOf.get(id).h + gap }
    }
    // Hauteur : chaque couloir se rapproche du milieu des couloirs auxquels il est relié, sans changer d'ordre
    // ni chevaucher son voisin.
    const neighbours = new Map(lanes.map(l => [l.id, []]))
    for (const lane of lanes)
        for (const d of lane.destinations || [])
            if (d.kind === "lane" && neighbours.has(d.laneId)) { neighbours.get(lane.id).push(d.laneId); neighbours.get(d.laneId).push(lane.id) }
    for (let pass = 0; pass < 6; pass++) {
        const sweep = pass % 2 ? lists.slice().reverse() : lists
        for (const list of sweep) {
            const wanted = list.map(id => {
                const n = neighbours.get(id).filter(x => columns.get(x) !== columns.get(id))
                return n.length ? n.reduce((a, x) => a + y.get(x) + sizeOf.get(x).h / 2, 0) / n.length - sizeOf.get(id).h / 2 : y.get(id)
            })
            settleColumn(wanted, list.map(id => sizeOf.get(id).h + gap)).forEach((top, i) => y.set(list[i], top))
        }
    }
    let minY = Infinity
    for (const v of y.values()) minY = Math.min(minY, v)
    const result = {}, occupied = []
    function place(id, point) {
        result[id] = point
        occupied.push(Object.assign({id}, point, sizeOf.get(id)))
    }
    // Preserve user positions, but the automatic frames must avoid them (including after a resize).
    for (const lane of lanes)
        if (Number.isFinite(saved?.[lane.id]?.x) && Number.isFinite(saved?.[lane.id]?.y))
            place(lane.id, {x: saved[lane.id].x, y: saved[lane.id].y})
    // Un couloir gêné reste du côté où il était : au-dessus du cadre posé si son milieu est plus haut, au-dessous
    // sinon. Les couloirs qui le précèdent montent avec lui, les suivants descendent.
    const base = Number.isFinite(minY) ? minY : 0
    for (const list of lists) {
        const free = list.filter(id => !result[id])
        const near = free.map(id => {
            const x = colX[columns.get(id)], w = sizeOf.get(id).w
            return occupied.filter(f => x < f.x + f.w + gap && x + w + gap > f.x).sort((a, b) => a.y - b.y)
        })
        const hits = (f, top, h) => top < f.y + f.h + gap && top + h + gap > f.y
        const wanted = free.map(id => y.get(id) - base)
        let lastUp = -1
        free.forEach((id, i) => {
            const h = sizeOf.get(id).h
            if (near[i].some(f => hits(f, wanted[i], h) && wanted[i] + h / 2 < f.y + f.h / 2)) lastUp = i
        })
        const tops = wanted.slice()
        let ceiling = Infinity
        for (let i = lastUp; i >= 0; i--) {
            const h = sizeOf.get(free[i]).h
            let top = Math.min(wanted[i], ceiling - gap - h)
            for (const f of near[i].slice().reverse())
                if (hits(f, top, h)) top = f.y - gap - h
            tops[i] = ceiling = top
        }
        let floor = lastUp >= 0 ? tops[lastUp] + sizeOf.get(free[lastUp]).h + gap : -Infinity
        for (let i = lastUp + 1; i < free.length; i++) {
            const h = sizeOf.get(free[i]).h
            let top = Math.max(floor, wanted[i])
            for (const f of near[i])
                if (hits(f, top, h)) top = f.y + f.h + gap
            tops[i] = top
            floor = top + h + gap
        }
        free.forEach((id, i) => place(id, {x: colX[columns.get(id)], y: tops[i]}))
    }
    return result
}

// Liens entre couloirs de la vue d'ensemble. links : [{id, from:{x,y}, to:{x,y}}] (sortie d'un renvoi, entrée
// d'une arrivée) ; frames : rectangles des couloirs {x, y, w, h}. Un lien coude une fois dans l'écart devant sa
// cible ; s'il traverserait un cadre, il passe par un couloir libre entre les cadres. Chaque lien a sa piste.
// Rend [{id, points, path, mid}].
function sessionLinks(links, frames, m) {
    const eps = 0.5
    const blocks = (x0, x1, y, among) => (among || frames).some(f => f.x < Math.max(x0, x1) - eps && f.x + f.w > Math.min(x0, x1) + eps
                                                    && y > f.y - eps && y < f.y + f.h + eps)
    const columnBlocks = (x, y0, y1) => frames.some(f => x > f.x - eps && x < f.x + f.w + eps
                                                         && f.y < Math.max(y0, y1) - eps && f.y + f.h > Math.min(y0, y1) + eps)
    // Bornes libres autour d'une abscisse : du bord droit du cadre précédent au bord gauche du suivant.
    const freeAfter = x => Math.min(Infinity, ...frames.filter(f => f.x >= x - eps).map(f => f.x))
    const freeBefore = x => Math.max(-Infinity, ...frames.filter(f => f.x + f.w <= x + eps).map(f => f.x + f.w))
    const corridorNear = (x0, x1, around) => {
        const span = frames.filter(f => f.x < Math.max(x0, x1) - eps && f.x + f.w > Math.min(x0, x1) + eps)
        const candidates = [Math.min(...span.map(f => f.y)) - 2 * m.linkStub]
            .concat(span.map(f => f.y + f.h + 2 * m.linkStub), span.map(f => f.y - 2 * m.linkStub))
            .filter(c => Number.isFinite(c) && !blocks(x0, x1, c))
        return candidates.length ? candidates.sort((p, q) => Math.abs(p - around) - Math.abs(q - around))[0] : around
    }
    const plans = links.map(l => {
        const a = l.from, b = l.to
        const room = 6 * m.linkStub
        // Cible à gauche de sa source (cadre déplacé à la main) : sortie vers la droite, retour par un couloir
        // libre au-dessus ou au-dessous des cadres, entrée par la gauche. Aucune verticale dans un cadre.
        if (b.x < a.x + 2 * m.linkStub) {
            const after = {lo: a.x, hi: Math.min(freeAfter(a.x + 1), a.x + room)}
            const before = {lo: Math.max(freeBefore(b.x), b.x - room), hi: b.x}
            return {l, gaps: [after, before], corridor: corridorNear(before.lo, after.hi, (a.y + b.y) / 2)}
        }
        const before = {lo: Math.max(a.x, freeBefore(b.x)), hi: b.x}
        // Un renvoi est dessiné en retrait du bord de son couloir : ce cadre ne barre pas son propre lien.
        const holds = (f, p) => p.x >= f.x - eps && p.x <= f.x + f.w + eps && p.y >= f.y - eps && p.y <= f.y + f.h + eps
        const others = frames.filter(f => !holds(f, a) && !holds(f, b))
        if (Math.abs(a.y - b.y) < eps && !blocks(a.x, b.x, a.y, others)) return {l, straight: true}
        if (!blocks(a.x, before.lo + 1, a.y, others) && !columnBlocks((before.lo + before.hi) / 2, a.y, b.y))
            return {l, gaps: [before]}
        // Couloir : sortie dans l'écart après la source, horizontale libre, entrée dans l'écart devant la cible.
        const after = {lo: a.x, hi: Math.min(freeAfter(a.x + 1), b.x)}
        const span = frames.filter(f => f.x < before.lo - eps && f.x + f.w > after.hi + eps)
        const candidates = [Math.min(...span.map(f => f.y)) - 2 * m.linkStub]
            .concat(span.map(f => f.y + f.h + 2 * m.linkStub), span.map(f => f.y - 2 * m.linkStub))
            .filter(c => Number.isFinite(c) && !blocks(after.hi, before.lo, c))
        const mid = (a.y + b.y) / 2
        const cy = candidates.length ? candidates.sort((p, q) => Math.abs(p - mid) - Math.abs(q - mid))[0] : mid
        return {l, gaps: [after, before], corridor: cy}
    })
    // Pistes : une verticale par lien et par écart ; horizontales de couloir décalées d'une piste chacune.
    const items = [], spacing = trackSpacing(m)
    plans.forEach((p, k) => (p.gaps || []).forEach((g, j) => {
        const b = j === p.gaps.length - 1 ? p.l.to : {x: p.l.to.x, y: p.corridor}
        const a = j === 0 ? p.l.from : {x: p.l.from.x, y: p.corridor}
        items.push({key: k + ":" + j, group: k + ":" + j, gap: Math.round(g.lo) + "/" + Math.round(g.hi), a, b, lo: g.lo + m.linkStub, hi: g.hi - m.linkStub})
    }))
    const xs = assignTracks(items, m)
    const corridors = {}
    plans.forEach((p, k) => { if (p.corridor !== undefined) (corridors[Math.round(p.corridor)] = corridors[Math.round(p.corridor)] || []).push(k) })
    // Un faisceau de couloir reste hors des cadres : centré s'il le peut, sinon tout entier du côté libre.
    const offset = {}
    const clear = (k, y) => !blocks(xs[k + ":0"], xs[k + ":1"], y)
    for (const key in corridors) {
        const list = corridors[key], n = list.length
        const layouts = [i => (i - (n - 1) / 2) * spacing, i => -i * spacing, i => i * spacing]
        const chosen = layouts.find(f => list.every((k, i) => clear(k, plans[k].corridor + f(i)))) || layouts[0]
        list.forEach((k, i) => { offset[k] = chosen(i) })
    }
    return plans.map((p, k) => {
        const a = p.l.from, b = p.l.to
        let pts
        if (p.straight) pts = [[a.x, a.y], [b.x, b.y]]
        else if (p.gaps.length === 1) pts = [[a.x, a.y], [xs[k + ":0"], a.y], [xs[k + ":0"], b.y], [b.x, b.y]]
        else {
            const cy = p.corridor + offset[k]
            pts = [[a.x, a.y], [xs[k + ":0"], a.y], [xs[k + ":0"], cy], [xs[k + ":1"], cy], [xs[k + ":1"], b.y], [b.x, b.y]]
        }
        return Object.assign({}, p.l, {points: pts, path: svgRounded(pts, m.linkRadius), mid: midPoint(pts)})
    })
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
