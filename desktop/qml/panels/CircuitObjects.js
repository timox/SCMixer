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
// A view tree, not the execution graph. Containment follows the API fields;
// reference endpoints remain references, never copied descendants.
function fieldNode(label, value, path, options = {}) {
    const branch = value !== null && typeof value === "object"
    const node = {key:JSON.stringify(path), label, value, objectId:options.objectId || "", children:[]}
    if (options.selection) node.selection = options.selection
    if (Array.isArray(value)) {
        node.label += " (" + value.length + ")"
        node.children = value.map((v,i) => {
            const item = options.items ? options.items(v,i) : {}
            return fieldNode(item.label || v?.name || v?.id || v?.symbol || String(i+1),
                v, path.concat(v?.id ? [v.id,v.revision ?? ""] : v?.symbol || i), item)
        })
    } else if (branch) {
        node.children = Object.entries(value).map(([k,v]) => {
            const item = options.fields?.[k] || {}
            return fieldNode(item.label || k, v, path.concat(k), item)
        })
    } else {
        const text = JSON.stringify(value)
        if (text !== undefined) node.label += ": " + (text.length > 72 ? text.slice(0,72) + "…" : text)
    }
    return node
}
function hierarchy(circuit) {
    if (!circuit) return []
    const object = o => ({label:name(circuit,o), objectId:o.id})
    // Order follows the document, including future fields not explicitly named.
    return [fieldNode("Circuit · " + circuit.name, circuit, ["Circuit"], {fields:{
        input:{label:"Input",objectId:circuit.input.id},
        processingGraph:{label:"ProcessingGraph",fields:{
            routing:{label:"Routing",items:object},
            components:{label:"ComponentInstances",items:object},
            connections:{label:"Connections",items:c=>({label:
                endpoint(circuit,c.source).label+" → "+endpoint(circuit,c.destination).label})},
            parameterBindings:{label:"ParameterBindings"}
        }},
        output:{label:"Output",items:object},
        componentDefinitions:{label:"ComponentDefinitions",items:d=>({label:d.name})}
    }})]
}
// Group according to the actual catalog fields; no invented DSP or category.
function grouped(items, category, item) {
    const groups = new Map()
    for (const value of items) {
        const group = category(value)
        if (!groups.has(group)) groups.set(group, [])
        groups.get(group).push(value)
    }
    return Array.from(groups, ([group, values])=>({
        key:JSON.stringify(["group",group]), label:group+" ("+values.length+")",
        children:values.map(value=>item(value,group))
    }))
}
function effectTree(parameters, categoryLabel) {
    const items = Object.values(parameters?.source?.lp?.scDsp || {}).filter(e=>e.vst3 && e.variantId)
    const result = grouped(items, e=>categoryLabel(e.category) || qsTr("Sans catégorie"), (e,group)=>({
        key:JSON.stringify(["effect",group,e.variantId]),label:e.name || e.label,
        selection:e.variantId,value:e,children:[]
    }))
    // Existing stage descriptors also advertise directly insertable native
    // stages (EQ, sidechain). Do not reconstruct their controls or IDs.
    const seen = new Set(items.map(e=>e.variantId))
    const stages = []
    for (const section of parameters?.sections || []) {
        const descriptors = section.path.reduce((value,key)=>value?.[key],parameters)
        for (const descriptor of Object.values(descriptors || {})) {
            const effect = descriptor?.vst3Effect
            if (!effect || seen.has(effect.variantId)) continue
            seen.add(effect.variantId)
            stages.push({section:section.label,descriptor,effect})
        }
    }
    if (stages.length) result.unshift({
        key:JSON.stringify(["native-stages"]),label:qsTr("Étages SCMixer")+" ("+stages.length+")",
        children:grouped(stages,s=>s.section,(s,group)=>({
            key:JSON.stringify(["stage",group,s.effect.variantId]),label:s.effect.name,
            selection:s.effect.variantId,value:s.descriptor,children:[]
        }))
    })
    return result
}
function primitiveTree(primitives) {
    return grouped(primitives, p=>p.kind, (p,group)=>
        fieldNode(p.symbol, p, ["primitive",group,p.symbol], {selection:p.symbol}))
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
// A single serial predecessor is an unambiguous insertion point. Routing
// edges and sums can affect other destinations; choose their precise port instead.
function beforeAnchor(circuit, objectId) {
    const incoming = (circuit?.processingGraph.connections || []).filter(edge =>
        edge.destination.objectId === objectId && edge.operation === "series")
    if (incoming.length !== 1) return null
    const ref = incoming[0].source
    return insertionAnchor(circuit,ref) >= 0 ? ref : null
}
// Follow serial predecessors within the same branch. A sum resumes the
// splitter's parent chain; the splitter's individual output starts a new one.
function dryAnchors(circuit, ref) {
    const ports = anchors(circuit)
    const result = []
    const seen = new Set()
    while (ref) {
        const index = insertionAnchor(circuit,ref)
        if (index < 0 || seen.has(index)) break
        seen.add(index)
        result.push(ports[index])
        const object = endpoint(circuit,ref).object
        if (!object || object.splitter || routingOwner(circuit,object.id)) break
        ref = beforeAnchor(circuit,object.sum?.splitterId || object.id)
    }
    return result.reverse()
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
// A removable bus has no series processing and receives no routed signal.
function removableBus(circuit, id) {
    return !!circuit?.processingGraph.routing.some(object => object.id === id) &&
        !circuit.processingGraph.connections.some(edge =>
            (edge.operation === "series" && edge.source.objectId === id) ||
            (edge.operation === "route" && edge.destination.objectId === id))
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
