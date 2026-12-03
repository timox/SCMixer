import QtQuick
import QtQuick.Controls
import QtTest
import "../../../desktop/qml"

TestCase {
    name: "ParcoursErgonomie"
    property var fenetre
    QtObject {
        id: api
        property bool connected: true
        property string baseUrl: "http://127.0.0.1:3100"
        property var mutations: []
        signal responseReceived(string method, string path, var body)
        signal eventReceived(string type, var data)
        signal requestFailed(string method, string path, string code, string message)
        function get(path) {}
        function put(path, body) { mutations.push(path) }
        function post(path, body) { mutations.push(path) }
        function patch(path, body) { mutations.push(path) }
        function del(path) { mutations.push(path) }
    }
    Component {
        id: mixer
        MixerWindow {
            fichierEspaces: testDspNotesLocation
            client: api
            store: testStore
            curves: testCurves
            vasio: null
            waveformStream: null
        }
    }
    function chercher(item, correspond) {
        if (correspond(item)) return item
        for (const enfant of item.children || []) {
            const trouve = chercher(enfant, correspond)
            if (trouve) return trouve
        }
        return null
    }
    function init() {
        testBridge.reset()
        api.mutations = []
        fenetre = createTemporaryObject(mixer, null)
        verify(fenetre)
        fenetre.width = 1280
        fenetre.height = 800
        fenetre.requestActivate()
        wait(100)
    }
    function demarrerPriseSimulee() {
        const etat = JSON.parse(JSON.stringify(stateFixture))
        etat.recording = {state: "recording", recordedSeconds: 65, sampleRate: 48000,
            sampleFormat: "int24", channels: 2, bytes: 12000000, file: "prise.wav",
            stopReason: null, error: null}
        testBridge.applyState(etat)
        fenetre.choisir(3)
        wait(80)
    }
    function test_flecheAfficheTraitements() {
        const mixage = chercher(fenetre.menuBar, item => item.text === "Mixage" && item.checkable)
        verify(mixage)
        mixage.forceActiveFocus()
        keyClick(Qt.Key_Right)
        tryCompare(fenetre, "onglet", 1, 500)
    }
    function test_panicAccessibleAuClavier() {
        const panic = findChild(fenetre, "bar-panic")
        verify(panic)
        verify(panic.activeFocusOnTab, "Panic doit être accessible par Tab")
        compare(panic.Accessible.role, Accessible.Button)
        verify(panic.Accessible.name.length > 0)
    }
    function test_arretVisiblePendantPrise() {
        demarrerPriseSimulee()
        const transport = findChild(fenetre, "recording")
        const stop = findChild(fenetre, "rec-stop")
        verify(stop.visible && stop.enabled)
        const gauche = stop.mapToItem(transport, 0, 0).x
        const droite = stop.mapToItem(transport, stop.width, 0).x
        verify(gauche >= 0 && droite <= transport.width,
               "Arrêt à [" + gauche + ", " + droite + "] dans " + transport.width + " px")
    }
    function test_navigationSansCommandeAudio() {
        demarrerPriseSimulee()
        fenetre.choisir(0)
        wait(80)
        compare(api.mutations.length, 0)
    }
    function test_creationEspaceExpliqueNomDejaPris() {
        const nav = fenetre.menuBar
        const nouveau = chercher(nav, item => item.text === "+" && typeof item.clicked === "function")
        verify(nouveau)
        mouseClick(nouveau)
        const editeur = findChild(nav, "workspace-editor")
        tryCompare(editeur, "opened", true)
        const nom = chercher(editeur.contentItem, item => item.placeholderText === "Nom de l’espace")
        const console = chercher(editeur.contentItem, item => item.text === "Console" && item.checkable)
        verify(nom && console)
        nom.text = "Session"
        mouseClick(console)
        const creer = chercher(editeur.footer, item => item.text === "Créer" && typeof item.clicked === "function")
        verify(creer)
        compare(creer.enabled, false)
        verify(chercher(editeur.contentItem, item => item.visible && typeof item.text === "string"
            && /nom.*(utilisé|pris|existe|réservé)/i.test(item.text)),
            "Expliquer le nom déjà pris au voisinage du champ")
    }
}
