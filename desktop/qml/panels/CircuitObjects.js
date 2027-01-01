// Display projection of the API document. No inferred processing, graph
// mutation, parameter defaults or generated business identities.
function definition(circuit, instance) {
    return circuit?.componentDefinitions.find(d =>
        d.id === instance?.definition?.id && d.revision === instance.definition.revision)
}
function objects(circuit) {
    return circuit ? [circuit.input, ...circuit.processingGraph.routing,
        ...circuit.processingGraph.components, ...circuit.output] : []
}
function name(circuit, object) {
    if (!object) return ""
    if (object === circuit.input) return qsTr("Entrée")
    if (circuit.output.includes(object)) return qsTr("Sortie")
    return definition(circuit, object)?.name || object.name || object.id
}
function portLabel(circuit, object, id) {
    const splitter = object?.sum ? circuit.processingGraph.components.find(c => c.id === object.sum.splitterId)?.splitter : object?.splitter
    const index = splitter?.bands.findIndex(b => b.portId === id) ?? -1
    if (index < 0) return id
    const band = splitter.bands[index]
    return qsTr("Bande %1").arg(index+1) + (band.fromHz === undefined ? "" : " · " + band.fromHz + "–" + band.toHz + " Hz")
}
function endpoint(circuit, ref) {
    const object = objects(circuit).find(o => o.id === ref.objectId)
    const port = object?.ports.find(p => p.id === ref.portId)
    return {object, port, label: name(circuit, object) + " · " + portLabel(circuit, object, ref.portId)}
}
function rows(circuit) {
    if (!circuit) return []
    const result = []
    function add(label, value, depth, objectId) {
        result.push({label, value, depth, objectId: objectId || ""})
    }
    function fields(object, depth) {
        for (const [k,v] of Object.entries(object || {}))
            if (k !== "id") add(k, v, depth)
    }
    add("Circuit · " + circuit.name, circuit, 0)
    add("Input", circuit.input, 1, circuit.input.id)
    fields(circuit.input, 2)
    const graph = circuit.processingGraph
    add("ProcessingGraph", graph, 1)
    add("Routing (" + graph.routing.length + ")", graph.routing, 2)
    for (const o of graph.routing) add(name(circuit,o), o, 3, o.id)
    add("ComponentInstances (" + graph.components.length + ")", graph.components, 2)
    for (const o of graph.components) {
        add(name(circuit,o), o, 3, o.id)
        fields(o, 4)
    }
    add("Connections (" + graph.connections.length + ")", graph.connections, 2)
    add("ParameterBindings (" + graph.parameterBindings.length + ")", graph.parameterBindings, 2)
    add("Output", circuit.output, 1)
    for (const o of circuit.output) add(name(circuit,o), o, 2, o.id)
    add("ComponentDefinitions (" + circuit.componentDefinitions.length + ")", circuit.componentDefinitions, 1)
    for (const d of circuit.componentDefinitions) {
        add(d.name, d, 2)
        for (const [k,v] of Object.entries(d)) {
            if (["id","name","revision"].includes(k)) continue
            add(k, v, 3)
            if (k === "composition") {
                add("nodes (" + v.nodes.length + ")", v.nodes, 4)
                for (const n of v.nodes) add(n.id + " · " + n.primitive, n, 5)
            }
        }
    }
    for (const k of ["publicInterface","presentation","buildTarget","supervisor"])
        add(k, circuit[k], 1)
    return result
}
function anchors(circuit) {
    if (!circuit) return []
    return [...circuit.processingGraph.routing, ...circuit.processingGraph.components]
        .flatMap(o => o.ports.filter(p => p.direction === "output").map(p => ({
            label: name(circuit,o) + " · " + portLabel(circuit,o,p.id),
            ref: {objectId:o.id, portId:p.id}
        })))
}
function effects(parameters) {
    return Object.values(parameters?.source?.lp?.scDsp || {})
        .filter(e => e.vst3 && e.variantId)
        .map(e => ({label:e.name || e.label, selection:e.variantId}))
}
