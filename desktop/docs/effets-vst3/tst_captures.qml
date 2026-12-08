import QtQuick
import QtTest
import "../../qml"
import "Effets.js" as Exemples

TestCase {
    id: test
    name: "CapturesCatalogueVst"
    when: windowShown

    QtObject {
        id: api
        property bool connected: true
        property string baseUrl: ""
        signal eventReceived(string type, var data)
        signal responseReceived(string method, string path, var body)
        signal requestFailed(string method, string path, string code, string message)
    }
    QtObject {
        id: library
        property var document: ({
            directories: [], defaultDirectories: ["C:\\Program Files\\Common Files\\VST3"],
            blacklist: [], issues: [], scannedAt: "2026-12-04T11:40:00Z", effects: Exemples.effects
        })
        property bool loading: false
        property string error: ""
        function refresh() {}
    }
    QtObject {
        id: vst
        readonly property string beforeStage: "mix"
        property var catalog: library
        property var document: ({available: true})
        property bool loading: false
        property string error: ""
        function refresh() {}
    }
    QtObject {
        id: sourceGraph
        readonly property var graph: graphsFixture.sources["src-2"]
        function refresh() {}
    }
    QtObject {
        id: resources
        function source(id) { return id === "src-2" ? sourceGraph : null }
        function output(id) { return null }
    }

    Component {
        id: mixer
        MixerWindow {
            client: api
            store: testStore
            curves: testCurves
            waveformStream: null
            vasio: null
            processingResources: resources
            vstInserts: vst
            fichierEspaces: testDspNotesLocation
        }
    }

    function test_vue_data() {
        return [
            {tag: "1280", largeur: 1280, hauteur: 800},
            {tag: "1423", largeur: 1423, hauteur: 881},
            {tag: "355", largeur: 355, hauteur: 881}
        ]
    }
    function test_incidents() {
        const state = JSON.parse(JSON.stringify(stateFixture))
        const source = state.sources.find(s => s.width === 2)
        state.engine.status = "waitingTimox"
        testBridge.applyState(state)
        const entries = Array.from({length:11}, (_, i) => {
            const name = "Module " + String.fromCharCode(65+i)
            const folder = i < 7 ? "Dossier A" : "Dossier B"
            const file = "C:/Audio/VST3/" + folder + "/" + name + ".vst3"
            return {id:"exemple-"+i,name,folder,file,stage:"analysis",canRescan:true,at:"2026-12-04T01:00:00Z",
                raw:i<8 ? "Probe failed: Initialisation DLL échouée. [1114]" : "Command failed: host.exe probe",
                cause:i<8 ? {key:"dll-init-failed",label:"Échec de l’initialisation de la bibliothèque",code:"Windows 1114",detail:"Initialisation DLL échouée. [1114]"}
                          : {key:"probe-no-output",label:"Sonde sans message",code:null,detail:""}}
        })
        const original = library.document
        library.document = Object.assign({},original,{issues:entries})
        try {
            const win = createTemporaryObject(mixer,null,{visible:true,width:1423,height:881})
            win.afficherInsert(source.id,"")
            tryVerify(() => !!findChild(win,"vst-search"))
            let catalog = findChild(win,"vst-search")
            while (catalog && typeof catalog.effectChosen !== "function") catalog = catalog.parent
            verify(catalog)
            catalog.section = 3
            const list = findChild(win,"vst-incidents")
            tryCompare(list,"visible",true)
            tryVerify(() => list.count > 6)
            list.currentIndex = 3
            tryVerify(() => !!list.currentItem?.issue)
            findChild(list.currentItem,"vst-incident-detail").clicked()
            tryVerify(() => list.currentItem.detailed)
            wait(200)
            waitForRendering(win.contentItem)
            const shot = grabImage(win.contentItem.parent)
            const file = Qt.resolvedUrl("incidents-5bis.png").toString()
            shot.save(decodeURIComponent(file.slice(Qt.platform.os === "windows" ? 8 : 7)))
        } finally { library.document = original }
    }
    function test_vue(data) {
        const state = JSON.parse(JSON.stringify(stateFixture))
        const source = state.sources.find(s => s.width === 2)
        source.name = "VLC"
        source.displayName = "VLC"
        source.inserts = [
            {name: "Antresol", instanceId: "a19d380f-demo", generation: 1, beforeStage: "mix", status: "active"},
            {name: "BitterSweet", instanceId: "c72f810a-demo", generation: 2, beforeStage: "mix",
             status: "failed", reason: "L’hôte ne répond plus.", directConfirmed: true}
        ]
        state.engine.status = "running"
        testBridge.applyState(state)
        const win = createTemporaryObject(mixer, null, {visible: true})
        verify(win)
        win.afficherInsert(source.id, "")
        // Mesure du débordement de la version antérieure, qui imposait 760 px.
        if (data.largeur === 355 && !("vstEmpile" in win))
            win.minimumWidth = 0
        win.width = data.largeur
        win.height = data.hauteur
        tryCompare(win.contentItem, "width", data.largeur)
        tryVerify(() => findChild(win, "vst-source-choice") !== null)
        let catalog = findChild(win, "vst-search") || findChild(win, "vst-scan")
        while (catalog && typeof catalog.effectChosen !== "function")
            catalog = catalog.parent
        verify(catalog)
        catalog.effectChosen(Exemples.effects[0].path)
        if ("selectedPath" in catalog)
            tryCompare(catalog, "selectedPath", Exemples.effects[0].path)
        compare(testStore.sources.get(testStore.sources.indexOf(source.id)).inserts[1].status, "failed")
        wait(350)
        waitForRendering(win.contentItem)
        const shot = grabImage(win.contentItem.parent)
        compare(shot.width, data.largeur)
        compare(shot.height, data.hauteur)
        const file = Qt.resolvedUrl("apres-" + data.tag + ".png").toString()
        shot.save(decodeURIComponent(file.slice(Qt.platform.os === "windows" ? 8 : 7)))
    }
}
