.pragma library

const rates = {audio: "ar", control: "kr", scalar: "ir", demand: "dr"}
const signs = {"*": "×", "-": "−", "/": "÷"}

function rateOf(node) { return node.calculationRate || rates[node.rate] || node.rate }
function nodeLabel(node) {
    return (node.index ?? node.id) + "_" + (signs[node.operator] || node.operator || node.className || node.name)
}
function contains(stage, id) {
    if (Array.isArray(stage?.nodeIndices)) return stage.nodeIndices.includes(id)
    return !!stage?.nodeRange && id >= stage.nodeRange.from && id <= stage.nodeRange.to
}
function hasMembers(stage) { return Array.isArray(stage?.nodeIndices) ? !!stage.nodeIndices.length : !!stage?.nodeRange }

// Les coordonnées du graphe sont calculées à partir des dépendances compilées.
function layout(document, target, stageOnly, scale, metrics) {
    const source = document?.nodes || []
    const stages = document?.stages || []
    const membership = new Map()
    const visible = new Set()
    const outputCounts = new Map()
    for (const n of source) {
        const owners = stages.filter(s => contains(s, n.index ?? n.id))
        membership.set(n.id, owners)
        if (!stageOnly || contains(target, n.index ?? n.id)) visible.add(n.id)
    }
    // Conserver seulement les producteurs et consommateurs directement reliés à l'étage.
    for (const n of source)
        for (const input of n.inputs || []) {
            if (input.node === undefined) continue
            outputCounts.set(input.node, Math.max(outputCounts.get(input.node) || 0, input.output + 1))
            if (stageOnly && contains(target, n.index ?? n.id)) visible.add(input.node)
            if (stageOnly && contains(target, input.node)) visible.add(n.id)
        }

    const nodes = [], edges = [], layers = [], byId = new Map()
    const controls = new Map()
    for (const control of document?.controls || []) {
        if (!Number.isInteger(control.node) || !Number.isInteger(control.output)) continue
        if (!controls.has(control.node)) controls.set(control.node, [])
        controls.get(control.node).push(control)
    }
    const gap = metrics.gap * scale, margin = metrics.margin
    const rowPitch = (metrics.cardHeight + metrics.layerGap) * scale
    for (const raw of source) {
        if (!visible.has(raw.id)) continue
        const inputs = raw.inputs || []
        const parents = inputs.map(p => byId.get(p.node)).filter(Boolean)
        const level = parents.reduce((depth, parent) => Math.max(depth, parent.level + 1), 0)
        const outputs = raw.outputs ?? outputCounts.get(raw.id) ?? 0
        const namedControls = controls.get(raw.id) || []
        const portCount = Math.max(1, inputs.length, outputs)
        const labelWidth = (nodeLabel(raw).length + (rateOf(raw) || "").length + 4) * metrics.charWidth
        const width = Math.max(metrics.minWidth, labelWidth, portCount * metrics.portWidth,
                              ...namedControls.map(c => (c.name.length + String(c.default).length + 4) * metrics.charWidth * outputs))
        const node = {id: raw.id, raw: raw, label: nodeLabel(raw), rate: rateOf(raw), inputs: inputs,
                      controls: namedControls, outputs: outputs, level: level, width: width * scale,
                      height: metrics.cardHeight * scale, parents: parents, owners: membership.get(raw.id),
                      inStage: contains(target, raw.index ?? raw.id)}
        byId.set(raw.id, node)
        nodes.push(node)
        if (!layers[level]) layers[level] = []
        layers[level].push(node)
    }
    let graphWidth = 0
    for (const layer of layers) {
        if (!layer) continue
        const center = n => n.parents.length ? n.parents.reduce((sum, p) => sum + p.x + p.width / 2, 0) / n.parents.length : 0
        layer.sort((a,b) => center(a) - center(b) || a.id - b.id)
        let x = margin
        for (const n of layer) {
            n.x = x
            n.y = margin + n.level * rowPitch
            x += n.width + gap
        }
        graphWidth = Math.max(graphWidth, x - gap + margin)
    }
    for (const layer of layers) {
        if (!layer?.length) continue
        const last = layer[layer.length - 1]
        const shift = (graphWidth - (last.x + last.width + margin)) / 2
        for (const n of layer) {
            n.x += shift
            delete n.parents
        }
    }
    for (const n of nodes)
        n.inputs.forEach((input, slot) => {
            const parent = byId.get(input.node)
            if (!parent || !parent.outputs) return
            edges.push({from: parent.id, to: n.id, slot: slot, output: input.output, rate: parent.rate,
                        x1: parent.x + (input.output + 0.5) * parent.width / parent.outputs,
                        y1: parent.y + parent.height, x2: n.x + (slot + 0.5) * n.width / n.inputs.length, y2: n.y})
        })
    const zones = []
    for (const stage of stageOnly ? [target] : stages) {
        const members = nodes.filter(n => n.owners.includes(stage))
        if (!members.length) continue
        const x = Math.min(...members.map(n => n.x)), y = Math.min(...members.map(n => n.y))
        zones.push({stage: stage.stage, x: x - margin / 2, y: y - margin / 2,
                    width: Math.max(...members.map(n => n.x + n.width)) - x + margin,
                    height: Math.max(...members.map(n => n.y + n.height)) - y + margin})
    }
    return {nodes: nodes, edges: edges, zones: zones, width: graphWidth,
            height: nodes.length ? 2 * margin + (layers.length - 1) * rowPitch + metrics.cardHeight * scale : 0}
}
