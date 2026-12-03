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
    function test_vue(data) {
        const state = JSON.parse(JSON.stringify(stateFixture))
        const source = state.sources.find(s => s.width === 2)
        source.name = "VLC"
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
