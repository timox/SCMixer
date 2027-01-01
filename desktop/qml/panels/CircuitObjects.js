.pragma library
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
    if (object.id === circuit.input.id) return qsTr("Entrée")
    if (circuit.output.some(o=>o.id===object.id)) return qsTr("Sortie")
    if (object.splitter) return qsTr("Répartiteur")
    if (object.sum) return qsTr("Somme")
    if (object.wetDry) return qsTr("Wet/Dry")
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
    const result = []
    for (const o of [...circuit.processingGraph.routing, ...circuit.processingGraph.components])
        for (const p of o.ports)
            if (p.direction === "output") result.push({
                label: name(circuit,o) + " · " + portLabel(circuit,o,p.id),
                ref: {objectId:o.id, portId:p.id}
            })
    return result
}
function effects(parameters) {
    return Object.values(parameters?.source?.lp?.scDsp || {})
        .filter(e => e.vst3 && e.variantId)
        .map(e => ({label:e.name || e.label, selection:e.variantId}))
}

// Adapt only the geometry input of the already shared lane-map layout.
// Nothing here is an editable audio graph; destinations are the API edges.
function layoutRows(circuit) {
    return objects(circuit).map(o => ({
        id: o.id,
        kind: o.id === circuit.input.id ? "source" : circuit.output.some(p => p.id === o.id) ? "exit" : "bus",
        destinations: circuit.processingGraph.connections.filter(e => e.source.objectId === o.id)
            .map(e => ({kind:"lane", laneId:e.destination.objectId}))
    }))
}
function graphPorts(circuit, object, source) {
    // At circuit boundaries the port direction is expressed relative to the
    // external host, so the input boundary emits into the graph and vice versa.
    if (!circuit || !object) return []
    if (object.id === circuit.input.id) return source ? object.ports : []
    if (circuit.output.some(o => o.id === object.id)) return source ? [] : object.ports
    return object.ports.filter(p => p.direction === (source ? "output" : "input"))
}
function graphPortPoint(circuit, object, frame, portId, source) {
    const ports = graphPorts(circuit, object, source)
    const index = ports.findIndex(p => p.id === portId)
    if (index < 0) return null
    return {x:frame.x + (source ? frame.w : 0), y:frame.y + frame.h * (index + 1)/(ports.length + 1)}
}
function insertionAnchor(circuit, ref) {
    return anchors(circuit).findIndex(a => a.ref.objectId === ref.objectId && a.ref.portId === ref.portId)
}
function graphEdges(circuit, frames) {
    return (circuit?.processingGraph.connections || []).map((connection,i) => {
        const a = frames.find(f => f.id === connection.source.objectId)
        const b = frames.find(f => f.id === connection.destination.objectId)
        if (!a || !b) return null
        const from = graphPortPoint(circuit,a.object,a,connection.source.portId,true)
        const to = graphPortPoint(circuit,b.object,b,connection.destination.portId,false)
        return from && to ? {id:String(i),connection,from,to} : null
    }).filter(e => e !== null)
}

// Projection for the shared ParameterLinks control: stable public IDs only.
function linkLanes(circuit) {
    if (!circuit) return []
    return [{name:circuit.name,steps:circuit.processingGraph.components.map(instance => ({
        id:instance.id,
        hostParameters:{
            name:name(circuit,instance),
            controls:(definition(circuit,instance)?.parameters || [])
                .filter(p=>p.role !== "transport" && typeof instance.parameterValues[p.id] === "number")
                .map(p=>Object.assign({},p,{control:p.id,label:p.label || p.id}))
        },
        parameterLinks:circuit.processingGraph.parameterBindings.filter(b=>b.destination.instanceId===instance.id)
            .map(b=>({sourceStep:b.source.instanceId,sourceControl:b.source.parameterId,
                targetControl:b.destination.parameterId,depth:b.depth}))
    }))}]
}
function publicBindings(target, links) {
    return links.map(l=>({source:{instanceId:l.sourceStep,parameterId:l.sourceControl},
        destination:{instanceId:target,parameterId:l.targetControl},depth:l.depth}))
}

// A render-only projection of the FaustComposition request. Parameter and
// primitive identifiers remain the exact keys in the API document.
function compositionGraph(draft, primitives) {
    if (!draft) return null
    const input = {id:"audio:input",ports:Array.from({length:draft.inputs || 0},(_,i)=>({id:String(i),direction:"input",channels:1}))}
    const output = [{id:"audio:output",ports:Array.from({length:draft.inputs || 0},(_,i)=>({id:String(i),direction:"output",channels:1}))}]
    const routing = draft.parameters.map(p=>({id:"parameter:"+p.id,name:p.id,ports:[{id:"value",direction:"output",valueType:p.unit || "control"}]}))
    const components = draft.nodes.map(n=>{
        const signature = primitives.find(p=>p.symbol===n.primitive)
        return {id:"node:"+n.id,name:n.id+" · "+n.primitive,ports:[
            ...Object.entries(signature?.inputs || {}).map(([id,valueType])=>({id,direction:"input",valueType})),
            {id:"value",direction:"output",valueType:signature?.output || ""}
        ]}
    })
    const connections = []
    function connect(ref, objectId, portId) {
        if (!ref) return
        let source
        if ("input" in ref) source = {objectId:input.id,portId:String(ref.input)}
        else if ("parameter" in ref) source = {objectId:"parameter:"+ref.parameter,portId:"value"}
        else if ("node" in ref) source = {objectId:"node:"+ref.node,portId:"value"}
        else return // literal shown explicitly in the port inspector, not a processing node
        connections.push({source,destination:{objectId,portId},operation:"series"})
    }
    for (const n of draft.nodes)
        for (const [port,ref] of Object.entries(n.inputs)) connect(ref,"node:"+n.id,port)
    draft.outputs.forEach((ref,i)=>connect(ref,output[0].id,String(i)))
    return {name:draft.name,input,output,componentDefinitions:[],processingGraph:{routing,components,connections,parameterBindings:[]}}
}
function referenceChoices(draft, exclude) {
    if (!draft) return []
    const choices = []
    for (let i=0;i<draft.inputs;i++) choices.push({label:qsTr("Entrée %1").arg(i+1),ref:{input:i}})
    for (const p of draft.parameters) choices.push({label:qsTr("Paramètre · %1").arg(p.id),ref:{parameter:p.id}})
    for (const n of draft.nodes)
        if (n.id !== exclude) choices.push({label:qsTr("Nœud · %1").arg(n.id),ref:{node:n.id}})
    return choices
}

function routingOwner(circuit, id) {
    return !!circuit && (id===circuit.input.id || circuit.processingGraph.routing.some(o=>o.id===id))
}
function routes(circuit, owner) {
    return (circuit?.processingGraph.connections || []).filter(c=>c.operation==="route" && c.routingOwner===owner)
        .map(c=>({destination:c.destination,levelDb:c.levelDb,mute:c.mute,channelMap:c.channelMap}))
}
function routeTargets(circuit, id) {
    if (!circuit) return []
    return [...circuit.processingGraph.routing.filter(o=>o.id!==id), ...circuit.output].map(o=>{
        const isOutput=circuit.output.some(p=>p.id===o.id)
        const port = o.ports.find(p=>p.id===(isOutput?"out":"main"))
        return {label:name(circuit,o),ref:{objectId:o.id,portId:port.id},width:port.channels}
    })
}
