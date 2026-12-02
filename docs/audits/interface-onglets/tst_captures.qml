import QtQuick
import QtTest
import QtQuick.Controls
import "../../../desktop/qml"

TestCase {
    name: "EspaceMixer"
    QtObject {
        id: api
        property bool connected: true
        property string baseUrl: "http://127.0.0.1:3100"
        property var mutations: []
        signal responseReceived(string method, string path, var body)
        signal eventReceived(string type, var data)
        signal requestFailed(string method, string path, string code, string message)
        function get(path) {
            var m = path.match(/^\/api\/(sources|outputs)\/([^/]+)\/processing-graph$/)
            if (m && graphsFixture[m[1]][m[2]]) responseReceived("GET",path,graphsFixture[m[1]][m[2]])
        }
        function put(path, body) { mutations.push(path) }
        function post(path, body) { mutations.push(path) }
        function del(path) { mutations.push(path) }
        function patch(path, body) { mutations.push(path) }
    }
    Component {
        id: mixer
        MixerWindow { fichierEspaces: testDspNotesLocation; client: api; store: testStore; curves: testCurves; vasio: null; waveformStream: null }
    }

    function test_capture() {
        testBridge.reset()
        const w = createTemporaryObject(mixer, null)
        verify(w)
        w.width = 1280
        w.height = 800
        const names = ["mixage","traitements","mesures","session","diagnostic"]
        for (let i=0;i<5;i++) {
            w.choisir(i)
            if (i===1) w.afficherTraitements(stateFixture.sources[0].id,false)
            wait(140)
            const path = Qt.resolvedUrl("captures/"+names[i]+".png").toString().slice(8)
            grabImage(w.contentItem.parent).save(path)
        }
        w.choisir(3)
        const state = JSON.parse(JSON.stringify(stateFixture))
        state.recording = { state: "recording", file: "exemple.wav", recordedSeconds: 30, bytes: 8640000, channels: 2, sampleRate: 48000, sampleFormat: "int24" }
        testBridge.applyState(state)
        wait(100)
        const stop = findChild(w, "rec-stop")
        const panel = findChild(w, "recording")
        const point = stop.mapToItem(panel, 0, 0)
        console.log("Arrêt enregistrement : x =", point.x, "largeur bouton =", stop.width, "largeur panneau =", panel.width)
        w.choisir(1)
        const processing = findChild(w, "processing")
        for (const [page, name] of [["eq", "egaliseur"], ["bandCompressor", "multibande"]]) {
            processing.workspace.page = page
            wait(120)
            grabImage(w.contentItem.parent).save(Qt.resolvedUrl("captures/"+name+".png").toString().slice(8))
        }
        processing.workspace.page = "smoothing"
        wait(100)
        const sheet = findChild(findChild(processing.workspace,"page-loader").item, "toggle-dsp-implementation")
        verify(sheet)
        sheet.openSheet()
        tryVerify(() => sheet.popup.visible)
        wait(100)
        grabImage(sheet.popup.contentItem).save(Qt.resolvedUrl("captures/fiche.png").toString().slice(8))
        sheet.popup.close()
        w.choisir(0)
        w.ouvrir(findChild(w,"routing"))
        w.width = w.minimumWidth
        w.height = w.minimumHeight
        wait(100)
        grabImage(w.contentItem.parent).save(Qt.resolvedUrl("captures/mixage-compact.png").toString().slice(8))
    }
}
