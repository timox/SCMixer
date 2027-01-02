import QtQuick
import QtTest
import "../../qml/panels"

Item {
    id: testRoot
    width: 1400
    height: 900
    function document(revision, eventRevision) {
        const input = {id:"in",ports:[{id:"main",direction:"input",nature:"audio",role:"main",channels:2}]}
        const route = {id:"transit",name:"Transit",ports:[{id:"main",direction:"input",nature:"audio",channels:2},{id:"out",direction:"output",nature:"audio",channels:2}]}
        const output = {id:"out",ports:[{id:"out",direction:"output",nature:"audio",channels:2}]}
        const definition = {id:"faust.test",revision:"def",name:"Test",implementation:{kind:"faust"},
            parameters:[{id:"drive",min:1,max:24,default:7,unit:""}],publicInterface:{status:"defined"}}
        const component = {id:"step",definition:{id:definition.id,revision:definition.revision},
            ports:[{id:"main",direction:"input",nature:"audio",channels:2},{id:"out",direction:"output",nature:"audio",channels:2}],parameterValues:{drive:7},bypass:false}
        return {id:"model",name:"Circuit",revision,eventRevision,input,output:[output],componentDefinitions:[definition],
            processingGraph:{routing:[route],components:[component],parameterBindings:[],
                connections:[{source:{objectId:"transit",portId:"out"},destination:{objectId:"step",portId:"main"},operation:"series"}]},
            buildTarget:{format:"vst3"},publicInterface:{status:"not-modeled",parameters:null},
            presentation:{resource:"layout"},supervisor:{authoringAvailable:true,hotEjectionImplemented:false}}
    }
    QtObject {
        id: apiClient
        property bool connected: true
        signal eventReceived(string type, var data)
    }
    QtObject {
        id: apiResources
        property int reads: 0
        property var request: null
        property var reply: null
        property var compositionRequest: null
        property string requestedDefinition: ""
        function readComponentDefinition(id,owner,done) {
            requestedDefinition=id
            done(testRoot.document("revision-a",1).componentDefinitions[0],"")
        }
        function readFaustPrimitives(owner,done) {
            done([{symbol:"multiply",kind:"calculation",inputs:{a:"numeric",b:"numeric"},output:"numeric",implementation:{library:"Faust",symbol:"*"}}],"")
        }
        function publishFaustComposition(body,owner,done) {
            compositionRequest=body
            done({id:"composition-id",name:body.name},"")
        }
        function readCircuit(id, owner, done) { ++reads; done(testRoot.document("revision-a", 1), "") }
        function editCircuitRouting(id, body, owner, done) {
            request={id,body}
            reply=done
        }
        function editCircuitComponent(id, component, body, owner, done) {
            request = {id,component,body}
            reply = done
        }
        function insertCircuitComponent(id, body, owner, done) {
            request = {id,body}
            reply = done
        }
        function removeCircuitComponent(id, component, revision, owner, done) {
            request = {id,component,revision}
            reply = done
        }
    }
    CircuitObjectEditor {
        id: editor
        anchors.fill: parent
        modelId: "model"
        resources: apiResources
        client: apiClient
        parameters: ({source:{lp:{scDsp:{test:{id:"faust.test",variantId:"faust.test",name:"Test",vst3:true,engine:"faust",category:"Dynamics"}}}}})
    }
    SignalSpy {
        id: menuTrigger
        signalName: "triggered"
    }
    TestCase {
        name: "CircuitObjectEditor"
        when: windowShown

        // Le Menu Basic dispose ses entrées dans un ListView. Attendre la mise
        // en page puis passer par sa surface réelle, sans appeler le handler.
        function clickMenuEntry(menu, name) {
            tryVerify(()=>menu.opened)
            waitForPolish(menu.contentItem)
            const item = findChild(menu,name)
            verify(item !== null && item.visible && item.enabled)
            verify(waitForRendering(item))
            const point = item.mapToItem(menu.contentItem,item.width/2,item.height/2)
            verify(item.width > 0 && item.height > 0 &&
                point.x >= 0 && point.x < menu.contentItem.width &&
                point.y >= 0 && point.y < menu.contentItem.height,
                name + ": portage du point dans le menu " + point +
                ", entrée " + item.width + "×" + item.height +
                ", menu " + menu.contentItem.width + "×" + menu.contentItem.height)
            menuTrigger.target = item
            menuTrigger.clear()
            mouseMove(menu.contentItem,point.x,point.y)
            mouseClick(menu.contentItem,point.x,point.y)
            tryCompare(menuTrigger,"count",1)
            tryVerify(()=>editor.insertionOpen)
            menuTrigger.target = null
        }
        function test_compositionPublishedAsContract() {
            const composer=findChild(editor,"faust-composition-editor")
            verify(composer !== null)
            const draft={name:"Gain",description:"Gain explicite",inputs:1,
                parameters:[{id:"gain",unit:"",min:0,max:2,default:1,step:0.01}],
                nodes:[{id:"scale",primitive:"multiply",inputs:{a:{input:0},b:{parameter:"gain"}}}],
                outputs:[{node:"scale"}]}
            composer.begin(draft)
            tryVerify(()=>composer.opened)
            compare(composer.projected.processingGraph.connections.length,3)
            const publish=findChild(composer,"publish-faust-composition")
            verify(publish !== null)
            mouseClick(publish,publish.width/2,publish.height/2)
            compare(apiResources.compositionRequest,draft)
            verify(editor.publication.includes("composition-id"))
        }
        function test_hierarchyAndLibrary() {
            const panel=findChild(editor,"circuit-model-panel")
            const toggle=findChild(editor,"circuit-toggle-model")
            const canvas=findChild(editor,"object-graph")
            verify(panel !== null && toggle !== null && canvas !== null)
            verify(!panel.visible)
            const fullWidth=canvas.width
            mouseClick(toggle,toggle.width/2,toggle.height/2)
            tryVerify(()=>panel.visible && canvas.width<fullWidth)
            const tree=findChild(editor,"circuit-object-tree")
            verify(tree !== null)
            tree.collapse(0)
            tryCompare(tree,"rows",1)
            tree.expand(0)
            tryCompare(tree,"rows",1+editor.hierarchy[0].children.length)
            const children=editor.hierarchy[0].children
            const graph=children.find(n=>n.label==="ProcessingGraph")
            verify(graph.children.some(n=>n.label==="Connections (1)" && n.children.length===1))
            const instances=graph.children.find(n=>n.label==="ComponentInstances (1)")
            const instance=instances.children[0]
            compare(instance.objectId,"step")
            const port=instance.children.find(n=>n.label==="ports (2)").children[0]
            verify(port.children.some(n=>n.label==='direction: "input"'))
            const definition=children.find(n=>n.label==="ComponentDefinitions (1)").children[0]
            compare(definition.objectId,"")
            verify(definition.children.some(n=>n.label==="parameters (1)"))
            mouseClick(toggle,toggle.width/2,toggle.height/2)
            tryVerify(()=>!panel.visible && canvas.width>=fullWidth)
            const add=findChild(editor,"object-graph-insert-0")
            verify(add !== null)
            mouseClick(add,add.width/2,add.height/2)
            const menu=findChild(editor,"circuit-context-insert")
            clickMenuEntry(menu,"circuit-context-effect")
            const library=findChild(editor,"component-library-tree")
            verify(library !== null)
            tryCompare(library,"rows",1)
            library.expand(0)
            tryCompare(library,"rows",2)
            library.picked(editor.effects[0].children[0])
            compare(apiResources.requestedDefinition,"faust.test")
            verify(editor.effects[0].label.includes("Dynamique"))
            const choose=findChild(editor,"choose-component-definition")
            verify(choose.enabled)
            mouseClick(choose,choose.width/2,choose.height/2)
            compare(editor.effectSelection,"faust.test")
            compare(editor.insertionRef,{objectId:"transit",portId:"out"})
            editor.insertionOpen=false
        }
        function test_commandsUseRevisionAndNoReadback() {
            compare(apiResources.reads,1)
            verify(editor.ready)
            verify(editor.hierarchy[0].children.some(row => row.label === "ComponentDefinitions (1)"))
            compare(editor.insertionPorts[0].ref,{objectId:"transit",portId:"out"})
            const card = findChild(editor,"object-graph-node-step")
            verify(card !== null)
            mouseClick(card,card.width/2,card.height/2)
            compare(editor.selectedId,"step")
            mouseClick(card,card.width/2,card.height/2,Qt.RightButton)
            const objectMenu=findChild(editor,"circuit-context-object")
            tryVerify(()=>objectMenu.opened)
            verify(findChild(objectMenu,"circuit-context-before").visible)
            verify(findChild(objectMenu,"circuit-context-bypass").visible)
            verify(!findChild(objectMenu,"circuit-context-remove-bus").visible)
            objectMenu.close()
            tryVerify(()=>!objectMenu.visible)
            const add = findChild(editor,"object-graph-insert-0")
            verify(add !== null)
            mouseClick(add,add.width/2,add.height/2)
            compare(editor.insertionRef,{objectId:"transit",portId:"out"})
            const insertMenu=findChild(editor,"circuit-context-insert")
            tryVerify(()=>insertMenu.opened)
            insertMenu.close()
            tryVerify(()=>!insertMenu.visible)
            compare(apiResources.request,null)
            editor.editValue("drive","9")
            compare(apiResources.request,{id:"model",component:"step",body:{revision:"revision-a",values:{drive:9}}})
            verify(editor.pending)
            const updated = testRoot.document("revision-b",2)
            updated.processingGraph.components[0].parameterValues.drive = 9
            apiClient.eventReceived("models.changed",{id:"model",revision:2,circuit:updated})
            compare(editor.instance.parameterValues.drive,9)
            apiResources.reply(updated,"")
            compare(apiResources.reads,1)
            compare(editor.instance.parameterValues.drive,9)
            const link=findChild(editor,"object-graph-insert-0")
            mouseClick(link,link.width/2,link.height/2)
            clickMenuEntry(insertMenu,"circuit-context-splitter")
            findChild(editor,"circuit-insertion-cuts").text="200;2000"
            const insert=findChild(editor,"object-insert")
            verify(insert.enabled)
            mouseClick(insert,insert.width/2,insert.height/2)
            compare(apiResources.request.body,{revision:"revision-b",type:"splitter",after:{objectId:"transit",portId:"out"},
                mode:"bands",bands:3,cuts:[200,2000]})
            apiResources.reply(testRoot.document("revision-c",3),"")
            verify(editor.pending)
            apiClient.eventReceived("models.changed",{id:"model",revision:3,circuit:testRoot.document("revision-c",3)})
            const external = testRoot.document("revision-d",4)
            apiClient.eventReceived("models.changed",{id:"model",revision:4,circuit:external})
            compare(editor.circuit.revision,"revision-d")
            editor.pick("transit",null)
            editor.editRoute(-1,{objectId:"out",portId:"out"},"0",false,[{from:1,to:1},{from:2,to:2}])
            compare(apiResources.request.body,{revision:"revision-d",type:"destinations",objectId:"transit",
                destinations:[{destination:{objectId:"out",portId:"out"},levelDb:0,mute:false,channelMap:[{from:1,to:1},{from:2,to:2}]}]})
            apiResources.reply(null,"Conflit de révision")
            verify(editor.error.includes("Conflit de révision"))
            verify(editor.ready)
            compare(apiResources.reads,1)
        }
        function test_nativeBooleanParameterUsesConfirmedState() {
            const native = testRoot.document("native-a",editor.eventSeen+1)
            native.componentDefinitions[0].implementation.kind = "processing"
            native.componentDefinitions[0].parameters = [{id:"eqBand1Enabled",type:"boolean",label:"Point actif"}]
            native.processingGraph.components[0].parameterValues = {eqBand1Enabled:false}
            apiClient.eventReceived("models.changed",{id:"model",revision:native.eventRevision,circuit:native})
            editor.pick("step",null)
            let toggle = findChild(editor,"object-parameter-toggle-eqBand1Enabled")
            verify(toggle !== null)
            compare(toggle.checked,false)
            toggle.toggled(true)
            compare(apiResources.request,{id:"model",component:"step",body:{revision:"native-a",values:{eqBand1Enabled:true}}})
            compare(toggle.checked,false)
            const confirmed = JSON.parse(JSON.stringify(native))
            confirmed.revision="native-b"
            ++confirmed.eventRevision
            confirmed.processingGraph.components[0].parameterValues.eqBand1Enabled=true
            apiClient.eventReceived("models.changed",{id:"model",revision:confirmed.eventRevision,circuit:confirmed})
            apiResources.reply(confirmed,"")
            tryVerify(()=>findChild(editor,"object-parameter-toggle-eqBand1Enabled")?.checked)
        }
    }
}
