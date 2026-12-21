// Recognition by signal topology and controls, independent of file, labels and step IDs.
function hasControls(step, keys) {
    return keys.every(key => step.variant?.controls?.some(c => c.name === key))
}
function eq(s) { return hasControls(s, ["bassDb","bodyDb","presenceDb","airDb"]) }
function filter(s) { return hasControls(s, ["centerHz","filterQ"]) }
function problem(lanes) {
    if (lanes.some(l => l.steps.some(s => s.type === "vst3"))) return qsTr("VST3 exclu de la console fixe. Le modèle reste intact.")
    const sources = lanes.filter(l => l.kind === "source")
    const outputs = ["master","cue"].map(id => lanes.find(l => l.outputId === id))
    if (!sources.length || lanes.length !== sources.length + 2 || outputs.some(l => !l)
        || lanes.some(l => l.width !== 2)) return qsTr("La console demande des entrées stéréo, Master et Cue stéréo.")
    for (const l of lanes) {
        const input = l.kind === "source"
        if (input ? l.destinations.length !== 2 || !outputs.every(o => l.destinations.some(d => d.laneId === o.id))
                  : l.destinations.length !== 1 || l.destinations[0].kind !== "physical" || l.destinations[0].width !== 2)
            return qsTr("Routage incompatible sur %1").arg(l.name)
        if (input && (l.steps.filter(eq).length !== 1 || l.steps.filter(filter).length !== 1))
            return qsTr("%1 demande un EQ DJ quatre bandes et un VCF").arg(l.name)
        for (const s of l.steps) {
            if (s.channels && (s.channels.first !== 1 || s.channels.width !== 2))
                return qsTr("Traitement limité à une partie de la paire stéréo sur %1").arg(l.name)
            if (s.type !== "processing" || (s.custom ? !input || !(eq(s) || filter(s))
                : !s.bypass && !(input ? ["input","mix"] : ["eq","mix"]).includes(s.stage)))
                return qsTr("Traitement non pris en charge sur %1 · %2").arg(l.name).arg(s.model || s.type)
        }
        if (!l.steps.some(s => s.stage === "mix" && !s.custom && !s.bypass)
            || !l.steps.some(s => s.stage === (input ? "input" : "eq") && !s.custom && !s.bypass)
            || (input && l.steps.find(eq).bypass)) return qsTr("Chaîne incomplète ou EQ contourné sur %1").arg(l.name)
    }
    return ""
}
function order(lanes) {
    return lanes.filter(l => l.kind === "source").concat(["master","cue"].map(id => lanes.find(l => l.outputId === id)))
}
function point(lane) { return lane.id + (lane.kind === "source" ? "@entry" : "") }
