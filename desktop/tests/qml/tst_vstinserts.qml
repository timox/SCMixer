import QtQuick
import QtTest
import "../../qml/panels"

Item {
    id: root
    width: 355
    height: 800
    readonly property string path: "D:/FX/Laboratoire/Delay.vst3"
    QtObject {
        id: testClient
        property bool connected: true
    }
    QtObject {
        id: inventory
        property var document: ({})
    }
    QtObject {
        id: api
        property alias catalog: inventory
        property var document: ({available: true})
        property string beforeStage: "destination"
        property var calls: []
        property var ack: null
        function refresh() {}
        function add(id, path, owner, done) { calls.push([id, path]); ack = done }
        function addBefore(id,path,step,owner,done) { calls.push([id,path,step]); ack = done }
    }
    Component {
        id: form
        SourceInserts {
            width: root.width
            engineStatus: "running"
            client: testClient
            resource: api
            source: ({id: "src-3", name: "Deck C", width: 2, inserts: []})
            graph: [{stage: "avant", label: "Traitement amont"}, {stage: "destination", label: "Sortie aval"}]
        }
    }
    Component {
        id: sourcePanel
        VstSourcePanel { width: root.width; height: root.height; store: testStore; client: testClient; resource: api; dspLibrary: null }
    }
    Component {
        id: draggedEffect
        Item {
            property string pluginPath: root.path
            Drag.keys: ["application/x-scmixer-vst3-path"]
            Drag.source: this
            width: 1
            height: 1
        }
    }
    Component { id: card; VstInsertCard { width: root.width; connected: true; position: 1; pending: false; controlsOpen: false } }

    TestCase {
        name: "CartesInserts"
        function test_chainAndDisabledReasonAt420() {
            const panel = createTemporaryObject(form,root,{width:420})
            panel.graph = [{stage:"comp",label:"Compresseur multibande"},{stage:"destination",label:"Mix"}]
            const previous = findChild(panel,"vst-previous-stage")
            tryCompare(previous,"text","Compresseur multibande")
            verify(!previous.truncated)
            for (const [status,text] of [["stopped","Démarrer"],["waitingTimox","attend TimoxVasio"],["running","Choisissez"]]) {
                panel.engineStatus = status
                const reason = findChild(panel,"vst-add-reason")
                verify(reason.text.includes(text))
                verify(reason.visible)
                verify(!findChild(panel,"vst-insert-add").enabled)
            }
        }
        when: windowShown
        function init() {
            testClient.connected = true
            api.document = {available: true}
            api.calls = []
            api.ack = null
            inventory.document = {effects: [{name:"Delay", path: root.path}], blacklist: []}
        }
        function test_source_updates_while_panel_hidden() {
            const oldSource = {id:"src-live", name:"Ancien nom", width:2, inserts:[]}
            testBridge.applyState(Object.assign({}, stateFixture, {sources:[oldSource]}))
            const panel = createTemporaryObject(sourcePanel, root)
            compare(panel.sourceName, "Ancien nom")
            panel.visible = false
            wait(50)
            testBridge.applyState(Object.assign({}, stateFixture, {sources:[Object.assign({}, oldSource, {name:"Nom actuel"})]}))
            tryCompare(panel, "sourceName", "Nom actuel")
            testBridge.applyState(Object.assign({}, stateFixture, {sources:[{id:"src-new",name:"Source restante",width:2,inserts:[]}]}))
            tryCompare(panel,"sourceId","src-new")
            compare(panel.sourceName,"Source restante")

            testBridge.applyState(Object.assign({}, stateFixture, {sources:[]}))
            tryCompare(panel, "sourceId", "")
            compare(panel.sourceName, "")
            compare(panel.source, null)
            testBridge.reset()
        }
        function test_source_routed_pairs() {
            const source = {id:"src-pairs",name:"Platines",width:8,inputs:[9,11,13,15].map(first=>({first,width:2})),inserts:[]}
            try {
                testBridge.applyState(Object.assign({},stateFixture,{sources:[source]}))
                inventory.document = {effects:[{name:"Delay",path:root.path,layout:{inputs:[2],outputs:[2]}}]}
                const panel = createTemporaryObject(sourcePanel,root)
                panel.chooseEffect(root.path)
                const list = findChild(panel,"vst-insert-channels")
                compare(list.model.map(c=>c.first),[1,3,5,7])
                compare(list.currentIndex,-1)
                testBridge.applyState(Object.assign({},stateFixture,{sources:[Object.assign({},source,{routedWidth:2})]}))
                tryCompare(list,"count",0)
            } finally { testBridge.reset() }
        }
        function test_source_choices_show_ids() {
            const panel = createTemporaryObject(sourcePanel, root)
            verify(panel)
            verify(panel.sourceName.length > 0)
            const selector = findChild(panel, "vst-source-choice")
            verify(selector.displayText.includes(panel.sourceId))
            selector.popup.open()
            tryVerify(() => selector.delegateModel.items.count > 0)
            const row = selector.delegateModel.items.get(0).inItems
            verify(row)
            selector.popup.close()
        }
        function test_state_data() {
            return [
                {tag:"opening", label:"Ouverture…", fault:false},
                {tag:"active", label:"Actif", fault:false},
                {tag:"unresponsive", label:"Chaîne sans réponse", fault:false},
                {tag:"failed", label:"En panne", fault:true},
                {tag:"missing", label:"Introuvable", fault:true},
                {tag:"diagnostic", label:"diagnostic", fault:false}
            ]
        }
        function test_state(data) {
            const row = createTemporaryObject(card, root, {instance:{instanceId:"abcdefghijk",status:data.tag,name:"Delay"}})
            verify(row)
            compare(row.fault, data.fault)
            compare(findChild(row, "vst-status-abcdefghijk").text, data.label)
            verify(!findChild(row, "vst-eject-abcdefghijk"))
            const replacement = findChild(row,"vst-replace-abcdefghijk")
            compare(replacement.visible,data.tag === "missing")
            verify(!replacement.enabled)
            row.canReplace = true
            if (data.tag === "missing") verify(replacement.enabled)
            row.pending = true
            verify(!findChild(row, "vst-remove-abcdefghijk").enabled)
        }
        function test_position_and_selection() {
            const panel = createTemporaryObject(form, root)
            verify(panel)
            compare(panel.previousLabel, "Traitement amont")
            compare(panel.nextLabel, "Sortie aval")
            panel.chooseEffect(root.path)
            compare(api.calls.length, 0)
            compare(panel.selectedPath, root.path)
            const add = findChild(panel, "vst-insert-add")
            compare(add.text, "Insérer avant Sortie aval")
            verify(panel.insertEffect(root.path))
            compare(api.calls.length, 1)
            verify(!add.enabled)
            compare(panel.inserts.length, 0)
            panel.source = {id: "src-5", name: "Autre", width: 2, inserts: []}
            api.ack(false, "Ancienne source")
            compare(panel.errorText, "")
            verify(add.enabled)
        }
        function test_selectedInsertionPosition() {
            const panel = createTemporaryObject(form,root)
            panel.graph = [{stage:"avant",label:"Égaliseur",beforeStep:"etape-A"},{stage:"destination",label:"Mix",beforeStep:"etape-B"}]
            const pick = findChild(panel,"vst-insertion-position")
            tryCompare(pick,"visible",true)
            compare(pick.currentIndex,1)
            pick.activated(0)
            compare(panel.nextLabel,"Égaliseur")
            panel.chooseEffect(root.path)
            verify(panel.insertEffect(root.path))
            compare(api.calls,[["src-3",root.path,"etape-A"]])
        }
        function test_drop_selects_without_inserting() {
            const panel = createTemporaryObject(form, root)
            const item = createTemporaryObject(draggedEffect, root)
            const drop = findChild(panel, "vst-insert-drop")
            verify(drop)
            tryVerify(() => drop.width > 0 && drop.height > 0)
            const target = drop.mapToItem(root, drop.width / 2, drop.height / 2)
            item.Drag.active = true
            item.x = target.x
            item.y = target.y
            tryCompare(drop, "containsDrag", true)
            item.Drag.drop()
            compare(panel.selectedPath, root.path)
            compare(api.calls.length, 0)
        }
        function test_gates_and_disconnect() {
            const panel = createTemporaryObject(form, root)
            verify(panel)
            panel.chooseEffect(root.path)
            inventory.document = {effects:[{path:root.path, status:"unknown"}]}
            verify(!panel.insertEffect(root.path))
            inventory.document = {effects:[], blacklist:[root.path.toUpperCase()]}
            panel.chooseEffect(root.path, true)
            verify(!panel.insertEffect(root.path))
            inventory.document = {effects:[], blacklist:[]}
            panel.chooseEffect(root.path)
            verify(!panel.insertEffect(root.path))
            panel.chooseEffect(root.path, true)
            api.document = {available:false}
            verify(!panel.insertEffect(root.path))
            api.document = {available:true}
            panel.source = {id:"src-6",width:8,inserts:[]}
            compare(panel.insertionProblem,"")
            panel.source = {id:"src-6",width:2,inserts:[]}
            panel.engineStatus = "waitingTimox"
            verify(panel.insertionProblem.includes("attend TimoxVasio"))
            verify(!panel.insertEffect(root.path))
            panel.engineStatus = "running"
            testClient.connected = false
            verify(!panel.insertEffect(root.path))
            compare(api.calls.length, 0)
        }
    }
}
