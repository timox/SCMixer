import QtQuick
import QtTest
import "../../qml/tabs"
import "../../qml/controls"

Item {
    width: 1100
    height: 800
    QtObject {
        id: presetModel
        property bool connected: true
        property var list: []
        property string error: ""
        signal saved(double request, string name)
        function dismissError() { error = "" }
        signal circuitCreated(double request, string id, string target, string name)
        property var circuitRequest: ({})
        function saveCircuit(name, target, sourceId, ports) {
            circuitRequest = {name,target,sourceId,ports}
            return 11
        }
        function openCircuit(id) { circuitRequest = {id}; return 13 }
        signal circuitResolved(string id, string action, string savedId, string error)
        signal eventReceived(string type, var data)
        function resolveCircuit(id, action) { circuitRequest = {id,action} }
        function copyCircuit(name,id) {
            circuitRequest = {name,id}
            return 12
        }
    }
    QtObject {
        id: physicalInventory
        property var channels: []
        property string error: ""
        property int reads: 0
        function refresh() { ++reads; channels = [] }
    }
    QtObject {
        id: inputs
        property int count: 1
        signal configurationChanged()
        function get(i) { return {id:"src-1",name:"Source",width:2,inputs:[{first:1,width:2}]} }
    }
    CircuitDialog {
        id: home
        resource: presetModel
        physicalOutputs: physicalInventory
        sources: inputs
        connected: true
        property var openedCircuit: null
        onCircuitRequested: (id,target,name) => openedCircuit = {id,target,name}
    }
    CircuitSession {
        id: decision
        modelId: session.circuitId
        modelName: "Basse"
        client: presetModel
        resource: presetModel
        property string destination: ""
        onFinished: next => destination = next
    }
    PresetsTab {
        circuitSession: decision
        id: session
        resource: presetModel
        width: 1000
        height: 600
    }
    NativeModulationEditor {
        id: editor
        width: 640
        allowEnvelope: true
        effect: ({name:"Low End",variantId:"faust.lowend",engine:"faust",inputs:2,outputs:2,
            lfoTargets:[{parameter:"mix",depthControl:"modDepth_mix",min:-100,max:100,unit:"%"},
                        {parameter:"punch",depthControl:"modDepth_punch",min:-15,max:15,unit:"dB"}]})
        onEdited: values => modulations = values
    }
    TestCase {
        name: "CircuitAccueil"
        when: windowShown
        function child(item, name) { return findChild(item, name) }
        function test_reopenDirectly() {
            presetModel.list = [{id:"preset-8",name:"Basse",deliveryTarget:"vst3",circuit:true},
                                {id:"preset-1",name:"Mixeur"}]
            try {
                home.open()
                compare(home.page, "home")
                child(home.contentItem, "reopen-circuit").clicked()
                compare(home.sessions.length, 1)
                const list = child(home.contentItem, "circuit-sessions")
                tryVerify(() => !!list.itemAtIndex(0))
                list.itemAtIndex(0).clicked()
                compare(presetModel.circuitRequest.id, "preset-8")
                presetModel.circuitCreated(13, "preset-9", "vst3", "Basse")
                compare(home.openedCircuit, {id:"preset-9",target:"vst3",name:"Basse"})
                decision.openedModel("preset-8")
                session.circuitId = "preset-9"
                compare(child(session, "vst3-dsp-library"), null)
                compare(child(session, "vst3-configure-lfo"), null)
                verify(!child(session, "button-save").visible)
                compare(session.list.count, 0)
                const studio = child(session, "session-studio")
                verify(studio.enabled)
                presetModel.eventReceived("lanes.changed",{modelId:"preset-9"})
                verify(!studio.enabled)
                child(session, "save-current-circuit").clicked()
                compare(presetModel.circuitRequest,{id:"preset-9",action:"save"})
                presetModel.eventReceived("lanes.changed",{modelId:"preset-9"})
                presetModel.circuitResolved("preset-9","save","preset-8","")
                verify(decision.dirty)
                verify(!studio.enabled)
                child(session, "save-current-circuit").clicked()
                presetModel.circuitResolved("preset-9","save","preset-8","")
                verify(studio.enabled)
            } finally {
                home.close()
                session.circuitId = ""
                presetModel.list = []
            }
        }
        function test_closeDecision() {
            session.circuitId = "preset-11"
            decision.openedModel("")
            try {
                decision.ask("quit")
                child(decision.contentItem,"cancel-circuit-close").clicked()
                compare(decision.destination, "")
                decision.ask("home")
                child(decision.contentItem,"save-close-circuit").clicked()
                compare(presetModel.circuitRequest.action,"saveClose")
                presetModel.circuitResolved("preset-11","saveClose","","Disque plein")
                verify(decision.visible)
                compare(decision.error,"Disque plein")
                child(decision.contentItem,"discard-circuit").clicked()
                compare(presetModel.circuitRequest.action,"discard")
                presetModel.circuitResolved("preset-11","discard","","API injoignable")
                verify(decision.visible)
                compare(decision.destination, "")
                compare(decision.error, "API injoignable")
                child(decision.contentItem,"discard-circuit").clicked()
                presetModel.circuitResolved("preset-11","discard","","")
                compare(decision.destination,"home")
                presetModel.connected = false
                decision.ask("quit")
                verify(decision.offlineQuit)
                compare(child(decision.contentItem,"discard-circuit").text, "Quitter sans le moteur")
                verify(!child(decision.contentItem,"save-close-circuit").enabled)
                child(decision.contentItem,"discard-circuit").clicked()
                compare(decision.destination,"quit")
            } finally {
                presetModel.connected = true
                decision.close()
                session.circuitId = ""
            }
        }
        function test_modulationsDuTraitement() {
            const configure = child(editor, "vst3-configure-lfo")
            const addLfo = child(editor, "vst3-add-modulation")
            const rate = child(editor, "vst3-modulation-rate")
            const depth = child(editor, "vst3-modulation-depth")
            const parameter = child(editor, "vst3-modulation-parameter")
            configure.clicked()
            verify(child(editor, "vst3-modulation-sheet").visible)
            verify(!addLfo.enabled)
            parameter.currentIndex = parameter.find("mix")
            compare(rate.validator.locale, "C")
            compare(depth.validator.locale, "C")
            rate.text = "0.5"
            depth.text = "-101"
            verify(!addLfo.enabled)
            depth.text = "-20"
            verify(addLfo.enabled)
            addLfo.clicked()
            child(editor, "vst3-configure-envelope").clicked()
            compare(parameter.count, 1)
            compare(parameter.currentText, "punch")
            rate.text = "3.25"
            depth.text = "-5.5"
            const release = child(editor, "vst3-modulation-release")
            verify(release.visible)
            verify(!addLfo.enabled)
            release.text = "100.25"
            verify(addLfo.enabled)
            addLfo.clicked()
            verify(!configure.visible)
            compare(editor.modulations.length, 2)
        }
        function test_newCircuitUsesConfirmedIdentity() {
            home.openedCircuit = null
            presetModel.circuitRequest = ({})
            presetModel.list = []
            const dialog = home
            try {
                dialog.open()
                child(dialog.contentItem,"new-circuit").clicked()
                child(dialog.contentItem, "open-vst3-chain-editor").clicked()
                tryCompare(dialog, "visible", true)
                child(dialog.contentItem, "circuit-name").text = "Circuit VST"
                child(dialog.footer, "create-circuit-confirm").clicked()
                compare(presetModel.circuitRequest, {name:"Circuit VST",target:"vst3",sourceId:"",ports:[]})
                compare(home.openedCircuit, null)
                presetModel.circuitCreated(10,"preset-old","vst3","Autre")
                compare(home.openedCircuit, null)
                presetModel.circuitCreated(11,"preset-42","vst3","Circuit VST")
                compare(home.openedCircuit,{id:"preset-42",target:"vst3",name:"Circuit VST"})
                presetModel.list = [{id:"preset-8",name:"Collection",deliveryTarget:"vst3",circuitTemplate:true}]
                dialog.open()
                child(dialog.contentItem,"new-circuit").clicked()
                child(dialog.contentItem, "open-vst3-chain-editor").clicked()
                tryCompare(dialog,"visible", true)
                child(dialog.contentItem,"circuit-name").text = "Copie"
                child(dialog.contentItem,"circuit-copy").currentIndex = 0
                child(dialog.footer,"create-circuit-confirm").clicked()
                compare(presetModel.circuitRequest,{name:"Copie",id:"preset-8"})
                presetModel.circuitCreated(12,"preset-43","vst3","Copie")
                compare(home.openedCircuit.id,"preset-43")
            } finally {
                dialog.close()
                presetModel.list = []
            }
        }

        function test_standaloneStereoOutput() {
            presetModel.list = []
            const dialog = home
            try {
                dialog.open()
                child(dialog.contentItem,"new-circuit").clicked()
                child(dialog.contentItem, "open-standalone-chain-editor").clicked()
                tryCompare(dialog, "visible", true)
                physicalInventory.channels = [1,2]
                child(dialog.contentItem, "circuit-name").text = "xxx"
                child(dialog.contentItem, "circuit-source").currentIndex = 0
                const outputs = child(dialog.contentItem, "circuit-output-channels")
                const confirm = child(dialog.footer, "create-circuit-confirm")
                verify(!confirm.enabled)
                compare(outputs.model, ["Canaux 1–2"])
                outputs.activated(0)
                verify(confirm.enabled)
                confirm.clicked()
                compare(presetModel.circuitRequest.ports, [{firstChannel:1,width:2}])
                presetModel.circuitCreated(11,"preset-45","standalone","xxx")
            } finally {
                dialog.close()
                physicalInventory.channels = []
            }
        }

        function test_standaloneCircuitUsesReportedIndividualChannels() {
            home.openedCircuit = null
            presetModel.circuitRequest = ({})
            presetModel.list = []
            physicalInventory.channels = [1,2]
            physicalInventory.reads = 0
            const dialog = home
            try {
                dialog.open()
                child(dialog.contentItem,"new-circuit").clicked()
                child(dialog.contentItem, "open-standalone-chain-editor").clicked()
                tryCompare(dialog, "visible", true)
                compare(physicalInventory.reads, 1)
                compare(home.availableOutputChannels, [])
                child(dialog.contentItem,"circuit-name").text = "Console"
                child(dialog.contentItem,"circuit-source").currentIndex = 0
                physicalInventory.channels = [1,2,9,10,13]
                const format = child(dialog.contentItem, "circuit-output-format")
                const outputs = child(dialog.contentItem, "circuit-output-channels")
                compare(format.currentText, "Stéréo")
                compare(outputs.model, ["Canaux 1–2", "Canaux 9–10"])
                format.currentIndex = 1
                compare(outputs.model, ["Canal 1", "Canal 2", "Canal 9", "Canal 10", "Canal 13"])
                format.currentIndex = 0
                outputs.activated(1)
                compare(outputs.model, ["Canaux 1–2"])
                compare(dialog.ports, [{firstChannel:9,width:2}])
                const confirm = child(dialog.footer, "create-circuit-confirm")
                verify(confirm.enabled)
                physicalInventory.channels = [1,2]
                verify(!confirm.enabled)
                physicalInventory.channels = [1,2,9,10,13]
                confirm.clicked()
                compare(presetModel.circuitRequest, {name:"Console",target:"standalone",sourceId:"src-1",ports:[{firstChannel:9,width:2}]})
                presetModel.circuitCreated(11,"preset-44","standalone","Console")
                compare(home.openedCircuit.id, "preset-44")
            } finally {
                dialog.close()
                physicalInventory.channels = []
            }
        }

    }
}
