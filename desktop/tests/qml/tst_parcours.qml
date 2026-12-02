import QtQuick
import QtQuick.Controls
import QtTest
import QtCore
import "../../qml"

TestCase {
    name: "ParcoursErgonomie"
    property var fenetre
    Component { id: fichier; Settings { category: "Navigation" } }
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
        const etat = JSON.parse(JSON.stringify(stateFixture))
        etat.engine.status = "running"
        testBridge.applyState(etat)
        const panic = findChild(fenetre, "bar-panic")
        verify(panic)
        verify(panic.activeFocusOnTab, "Panic doit être accessible par Tab")
        compare(panic.Accessible.role, Accessible.Button)
        verify(panic.Accessible.name.length > 0)
        panic.forceActiveFocus()
        keyClick(Qt.Key_Space)
        compare(api.mutations, ["/api/processing/panic"])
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
    function test_arretGlobalEtPanicDansChaqueFamille() {
        demarrerPriseSimulee()
        fenetre.width = fenetre.minimumWidth
        const stop = findChild(fenetre, "bar-recording-stop")
        const panic = findChild(fenetre, "bar-panic")
        for (let i = 0; i < fenetre.familles.length; i++) {
            fenetre.choisir(i)
            for (const commande of [panic, stop]) {
                verify(commande.visible)
                verify(commande.mapToItem(fenetre.contentItem, 0, 0).x >= 0)
                tryVerify(() => commande.mapToItem(fenetre.contentItem, commande.width, 0).x <= fenetre.width,
                          500, commande.objectName + " doit tenir dans " + fenetre.width + " px")
            }
        }
        testBridge.applyEvent("recordingChanged", {state: "paused"})
        verify(stop.visible)
        stop.forceActiveFocus()
        keyClick(Qt.Key_Space)
        compare(api.mutations, ["/api/recording/stop"])
        verify(stop.visible)
        testBridge.applyEvent("recordingChanged", {state: "stopped"})
        tryCompare(stop, "visible", false)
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
    function test_fenetresConserventLesDeuxCreations() {
        const emplacement = String(testDspNotesLocation) + ".concurrence.ini"
        const a = createTemporaryObject(mixer, null, {fichierEspaces: emplacement})
        const b = createTemporaryObject(mixer, null, {fichierEspaces: emplacement})
        verify(a.configurer("Studio A", ["wave"], false), a.erreurEspaces)
        verify(b.configurer("Studio B", ["console"], false), b.erreurEspaces)
        const relue = createTemporaryObject(mixer, null, {fichierEspaces: emplacement})
        verify(relue.onglets.includes("Studio A") && relue.onglets.includes("Studio B"))
    }
    function test_modificationConcurrenteSignalee() {
        const emplacement = String(testDspNotesLocation) + ".conflit.ini"
        const a = createTemporaryObject(mixer, null, {fichierEspaces: emplacement})
        verify(a.configurer("Studio partagé", ["console"], false))
        const b = createTemporaryObject(mixer, null, {fichierEspaces: emplacement})
        b.choisir(b.onglets.indexOf("Studio partagé"))
        verify(a.configurer("Studio partagé", ["wave"], true), a.erreurEspaces)
        verify(!b.configurer("Studio partagé", ["outputs"], true))
        verify(b.erreurEspaces.includes("autre fenêtre"))
        verify(findChild(b, "console").visible)
        b.chargerEspaces()
        compare(b.erreurEspaces, "")
        verify(findChild(b, "wave").visible)
        const disque = createTemporaryObject(mixer, null, {fichierEspaces: emplacement})
        disque.choisir(disque.onglets.indexOf("Studio partagé"))
        verify(findChild(disque, "wave").visible)
        verify(!findChild(disque, "outputs").visible)
    }
    function test_restaurerDispositionIncomplete() {
        const emplacement = String(testDspNotesLocation) + ".incomplet.ini"
        const ini = createTemporaryObject(fichier, null, {location: emplacement})
        ini.setValue("espaces", JSON.stringify([
            {nom: "Incomplet", panneaux: ["wave", "panneau-retiré"], disposition: {}},
            {nom: "Dégradé", panneaux: ["console"], disposition: {
                ordre: [["console", "console"], ["inconnu"]], largeurs: ["large", null],
                hauteurs: {console: -42}, replies: 1
            }}
        ]))
        ini.sync()
        const restaurée = createTemporaryObject(mixer, null, {fichierEspaces: emplacement})
        restaurée.choisir(restaurée.onglets.indexOf("Incomplet"))
        verify(findChild(restaurée, "wave").visible)
        restaurée.choisir(restaurée.onglets.indexOf("Dégradé"))
        verify(findChild(restaurée, "console").visible)
        verify(restaurée.lireDisposition().hauteurs.console !== -42)
    }
}

