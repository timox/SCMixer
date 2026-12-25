.pragma library

const bandRoles = {
    2:["bandLow","bandHigh"], 3:["bandLow","bandMid","bandHigh"],
    4:["bandLow","bandLowMid","bandHighMid","bandHigh"],
    5:["bandLow","bandLowMid","bandMid","bandHighMid","bandHigh"],
    6:["bandLow","bandLowMid","bandMid","bandHighMid","bandHigh","bandAir"]
}
const badges = {processing:"synth",vst3:"vst",selector:"selector",splitter:"bus",sum:"bus"}
// Chaque bande est un couloir (kind "band") désigné par son répartiteur : une rangée de bande porte ce couloir
// dans row.lane (cible des commandes) et le couloir racine dans row.root (regroupement, défilement partagé).
function rows(lanes) {
    const result = []
    const byId = new Map(lanes.map(l => [l.id, l]))
    const names = {bandLow:qsTr("Grave"), bandLowMid:qsTr("Bas-médium"), bandMid:qsTr("Médium"),
        bandHighMid:qsTr("Haut-médium"), bandHigh:qsTr("Aigu"), bandAir:qsTr("Air")}
    function visit(root, owner, depth, role, title, caption, firstColumn, range) {
        const steps = (owner.steps || []).slice()
        // range : plage {fromHz, toHz} d'une rangée de bande, null pour un couloir racine (colonne Spectre).
        const row = {lane:owner, root, owner, steps, depth, role, title, caption, firstColumn, range:range || null, columns:[], branches:[]}
        result.push(row)
        let column = firstColumn
        for (const step of steps) {
            row.columns.push(column++)
            const bands = step.bands || []
            const branches = []
            let end = column
            bands.forEach((band,i) => {
                const bandLane = byId.get(band.laneId)
                if (!bandLane) return
                const childRole = role || bandRoles[bands.length]?.[i]
                const number = (i+1) + " / " + bands.length
                function frequency(hz) {
                    return hz >= 1000 ? Number((hz / 1000).toPrecision(4)) + " kHz" : hz + " Hz"
                }
                const range = band.fromHz != null && band.toHz != null ? frequency(band.fromHz) + " – " + frequency(band.toHz) : qsTr("Plage inconnue")
                const bounds = band.fromHz != null && band.toHz != null ? {fromHz:band.fromHz, toHz:band.toHz} : null
                const branch = visit(root, bandLane, depth+1, childRole, depth ? title + " › " + number : names[childRole], (depth ? "" : number + " · ") + range, column, bounds)
                branches.push(branch)
                end = Math.max(end, branch.endColumn)
            })
            if (branches.length) {
                row.branches.push({first:column, end})
                branches.forEach((branch, index) => {
                    branch.joinColumn = end
                    branch.lastBand = index === branches.length - 1
                })
            }
            column = end
        }
        row.endColumn = Math.max(firstColumn + 1, column)
        return row
    }
    for (const lane of lanes.filter(l => l.kind !== "band")) {
        const first = result.length
        const root = visit(lane,lane,0,"",lane.name,"",0)
        for (let i=first; i<result.length; ++i) result[i].totalColumns = root.endColumn
    }
    return result
}
function destinationId(d) {
    return d?.kind === "physical" ? "physical/" + d.firstChannel : "lane/" + d?.laneId
}
function destinationName(d, lanes) {
    if (d.kind === "physical") return qsTr("Canaux %1–%2").arg(d.firstChannel).arg(d.firstChannel+d.width-1)
    const lane = lanes.find(l=>l.id===d.laneId)
    return lane ? lane.name || d.label || d.laneId : d.label || qsTr("Couloir retiré")
}
// The choice also carries presentation and refusal metadata. Only routing fields belong in the command.
function destination(d) {
    const result = d.kind === "physical" ? {kind:d.kind,firstChannel:d.firstChannel,width:d.width} : {kind:d.kind,laneId:d.laneId}
    // Une QVariantList exposée par Qt peut échouer au test Array.isArray.
    if (typeof d.channelMap?.map === "function") result.channelMap = Array.from(d.channelMap, pair=>({from:pair.from,to:pair.to}))
    if (Number.isFinite(d.levelDb)) result.levelDb = d.levelDb
    if (typeof d.mute === "boolean") result.mute = d.mute
    return result
}

function parsePairs(text, sourceWidth, targetWidth) {
    return inspectPairs(text, sourceWidth, targetWidth).pairs ?? null
}
function inspectPairs(text, sourceWidth, targetWidth, targetName = qsTr("Destination")) {
    if (!(sourceWidth > 0 && targetWidth > 0)) return {hint: qsTr("Largeur de canal indisponible.")}
    const pairs = [], seen = new Set()
    for (const token of text.trim().split(/[,;]+/)) {
        const match = /^(\d+)\s*(?:→|-?>|:)\s*(\d+)$/.exec(token.trim())
        if (!match) return {hint: qsTr("Saisissez départ:arrivée, par exemple 1:1, 2:2.")}
        const from = Number(match[1]), to = Number(match[2]), key = from + "/" + to
        if (from < 1 || from > sourceWidth) return {hint: qsTr("Canal source %1 inexistant. Choisissez de 1 à %2.").arg(from).arg(sourceWidth)}
        if (to < 1 || to > targetWidth) return {hint: qsTr("%1 · canal %2 inexistant. Entrées de 1 à %3.").arg(targetName).arg(to).arg(targetWidth)}
        if (seen.has(key)) return {hint: qsTr("Paire %1:%2 répétée.").arg(from).arg(to)}
        pairs.push({from,to})
        seen.add(key)
    }
    const outputs = new Set()
    const sums = new Set()
    for (const p of pairs) {
        if (outputs.has(p.to)) sums.add(p.to)
        outputs.add(p.to)
    }
    const hint = pairs.map(p => qsTr("%1 vers %2").arg(p.from).arg(p.to)).join(", ")
    return {pairs, hint: hint + (sums.size ? qsTr(" · Somme sur %1").arg(Array.from(sums).join(", ")) : "")}
}
// Correspondance proposée par défaut : canal à canal, ou un bus mono réparti sur tous les canaux de la destination.
function defaultPairs(sourceWidth, targetWidth) {
    if (!(sourceWidth > 0 && targetWidth > 0)) return []
    if (sourceWidth === 1) return Array.from({length: targetWidth}, (_, i) => ({from: 1, to: i + 1}))
    return Array.from({length: Math.min(sourceWidth, targetWidth)}, (_, i) => ({from: i + 1, to: i + 1}))
}
function formatPairs(pairs) {
    return (pairs || []).map(p=>p.from+":"+p.to).join(", ")
}

function intersects(point,card,box) {
    return point.x < box.x+box.width && point.x+card.width > box.x && point.y < box.y+box.height && point.y+card.height > box.y
}
function cardPosition(index,frame,card,stored,fallback,obstacles = []) {
    const left=card.leftPad || 0
    const columns = Math.max(1,Math.floor((frame.width-left+card.gap)/(card.width+card.gap)))
    const initial = fallback || {x:left+(index%columns)*(card.width+card.gap),y:Math.floor(index/columns)*(card.height+card.gap)}
    const clamp = p => ({x:Math.max(left,Math.min(p.x,frame.width-card.width)),y:Math.max(0,Math.min(p.y,frame.height-card.height))})
    const point = clamp(Number.isFinite(stored?.x) && Number.isFinite(stored?.y) ? stored : initial)
    return obstacles.some(box => intersects(point,card,box)) ? clamp(initial) : point
}
function scene(row,allRows,width,card) {
    const left=card.leftPad || 0
    const columns = Math.max(1,Math.floor((width-left+card.gap)/(card.width+card.gap)))
    const nodes = {}, bands = []
    let x = 0, y = 0, column = 0
    for (const step of row.steps) {
        if (column === columns) { column=0; y+=card.height+card.gap }
        x=left+column*(card.width+card.gap)
        nodes[step.id]={x,y}
        column++
        if (step.type !== "splitter") continue
        y+=card.height+card.gap
        column=0
        const children = (step.bands || []).map(band => allRows.find(r => r.owner.id === band.laneId)).filter(Boolean)
        const across = Math.max(1,Math.min(children.length,Math.floor((width+card.gap)/(card.width+card.chrome+left+card.gap))))
        const boxWidth=(width-card.gap*(across-1))/across
        let bandY=y, tallest=0
        children.forEach((child,i) => {
            if (i && i%across === 0) { bandY+=tallest+card.gap; tallest=0 }
            const inner=scene(child,allRows,Math.max(card.width+left,boxWidth-card.chrome),card)
            const height=Math.max(inner.height,card.height+2*card.gap)+2*card.padding
            bands.push({owner:child.owner.id,x:(i%across)*(boxWidth+card.gap),y:bandY,width:boxWidth,height})
            tallest=Math.max(tallest,height)
        })
        if (children.length) y=bandY+tallest+card.gap
    }
    return {nodes,bands,height:Math.max(card.height,y+(column ? card.height : 0))}
}

function connections(lanes) {
    const edges = [], byId = new Map(lanes.map(lane => [lane.id,lane]))
    function port(owner,id,side) { return {owner,id,side} }
    function link(from,to,owner,after,structural = false) { edges.push({from,to,owner,after,structural}) }
    function visit(lane) {
        let previous = port(lane.id,"#entry","out")
        for (let i=0;i<lane.steps.length;i++) {
            const step = lane.steps[i]
            link(previous,port(lane.id,step.id,"in"),lane.id,previous.id === "#entry" ? null : previous.id)
            if (step.type === "splitter") {
                const end = lane.steps.findIndex(s => s.type === "sum" && s.splitterId === step.id)
                if (end < i) return
                const sum = lane.steps[end]
                for (const band of step.bands || []) {
                    const child = byId.get(band.laneId)
                    if (!child) continue
                    link(port(lane.id,step.id,"branch-out"),port(child.id,"#entry","branch-in"),child.id,null,true)
                    visit(child)
                    link(port(child.id,"#exit","branch-out"),port(lane.id,sum.id,"branch-in"),child.id,null,true)
                }
                previous = port(lane.id,sum.id,"out")
                i = end
            } else previous = port(lane.id,step.id,"out")
        }
        link(previous,port(lane.id,"#exit","in"),lane.id,previous.id === "#entry" ? null : previous.id)
    }
    for (const lane of lanes.filter(lane => lane.kind !== "band")) visit(lane)
    return edges
}
