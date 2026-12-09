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
                    return hz >= 1000 ? (hz / 1000).toLocaleString(Qt.locale(), "g", 4) + " kHz" : hz + " Hz"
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
    return lanes.find(l=>l.id===d.laneId)?.name || d.label || d.laneId
}
// The choice also carries presentation and refusal metadata. Only routing fields belong in the command.
function destination(d) {
    const result = d.kind === "physical" ? {kind:d.kind,firstChannel:d.firstChannel,width:d.width} : {kind:d.kind,laneId:d.laneId}
    if (Array.isArray(d.channelMap)) result.channelMap = d.channelMap.map(pair=>({from:pair.from,to:pair.to}))
    if (Number.isFinite(d.levelDb)) result.levelDb = d.levelDb
    if (typeof d.mute === "boolean") result.mute = d.mute
    return result
}

function parsePairs(text, sourceWidth, targetWidth) {
    if (!(sourceWidth > 0 && targetWidth > 0)) return null
    const pairs = [], seen = new Set()
    for (const token of text.trim().split(/[,;]+/)) {
        const match = /^(\d+)\s*(?:→|>|:)\s*(\d+)$/.exec(token.trim())
        if (!match) return null
        const from = Number(match[1]), to = Number(match[2]), key = from + "/" + to
        if (from < 1 || from > sourceWidth || to < 1 || to > targetWidth || seen.has(key)) return null
        pairs.push({from,to})
        seen.add(key)
    }
    return pairs
}
function formatPairs(pairs) {
    return (pairs || []).map(p=>p.from+"→"+p.to).join(", ")
}
