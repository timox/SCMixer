import SCMixer.Actions
import QtQuick
import QtQuick.Controls
import QtTest
import QtCore
import "../../qml"

TestCase {
    name: "ParcoursErgonomie"
    property var fenetre
    Component { id: fichier; Settings { category: "Navigation" } }
    Connections { target: GlobalActions; function onPanicRequested(enabled) { api.post("/api/processing/panic", {enabled}) }
        function onStopRequested() { api.post("/api/recording/stop", {}) }
    }
    QtObject {
        id: api
        property bool connected: true
        property bool connecting: false
        property string connectionError: ""
        property int connectionRequests: 0
        function start() { ++connectionRequests; connecting = true }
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
    QtObject { id: rec; readonly property var state: testStore.recording; property string error: "" }
    Component {
        id: mixer
        MixerWindow {
            fichierEspaces: testDspNotesLocation
            client: api
            recordingResource: rec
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
        fenetre.choisir(fenetre.onglets.indexOf("Session"))
        wait(80)
    }
    function test_reconnecterApiParActionExplicite() {
        api.connected = false
        api.connectionError = "Connexion refusée"
        api.connectionRequests = 0
        try {
            const barre = findChild(fenetre, "status-bar")
            const action = findChild(barre, "reconnect-api")
            verify(action)
            tryVerify(() => action.visible && action.enabled && action.width > 0)
            verify(waitForRendering(action))
            const p = action.mapToItem(barre, 0, 0)
            verify(p.x >= 0 && p.x + action.width <= barre.width)
            verify(p.y >= 0 && p.y + action.height <= barre.height)
            mouseClick(action)
            compare(api.connectionRequests, 1)
            tryCompare(action, "visible", false)
        } finally {
            api.connecting = false
            api.connectionError = ""
            api.connected = true
        }
    }
    function test_raccourcisDansChaqueFamilleEtSatellite() {
        demarrerPriseSimulee()
        const attendu = []
        function essayer() {
            keyClick(Qt.Key_Escape, Qt.ControlModifier)
            attendu.push("/api/processing/panic")
            tryCompare(api, "mutations", attendu)
            keyClick(Qt.Key_R, Qt.ControlModifier | Qt.ShiftModifier)
            attendu.push("/api/recording/stop")
            tryCompare(api, "mutations", attendu)
        }
        for (let i = 0; i < fenetre.familles.length; ++i) {
            fenetre.choisir(i)
            essayer()
        }
        fenetre.choisir(0)
        const panneau = findChild(fenetre, "console")
        panneau.flottant = true
        const satellite = panneau.fenetreFlottante
        try {
            tryCompare(satellite, "visible", true)
            satellite.requestActivate()
            tryCompare(satellite, "active", true)
            essayer()
        } finally { panneau.flottant = false }
    }
    QtObject {
        id: quitCommands
        property int calls: 0
        property var ack: null
        function stop(owner, done) { ++calls; ack = done }
    }
    QtObject {
        id: quitPresets
        property string error: ""
        property var names: []
        signal saved(var request, string name)
        function save(name) { names = names.concat([name]); return 7 }
    }
    // Menu « Quitter » : preset enregistré d'abord, puis arrêt de SuperCollider, puis fermeture.
    function test_quitterParLeMenuAvecPreset() {
        quitCommands.calls = 0
        quitPresets.names = []
        fenetre.engineCommands = quitCommands
        fenetre.presetsResource = quitPresets
        fenetre.askQuit()
        const dialog = findChild(fenetre, "quit-dialog")
        tryCompare(dialog, "opened", true)
        verify(findChild(fenetre, "quit-preset-name").text.indexOf("Fermeture du") === 0)
        findChild(fenetre, "quit-save-preset").checked = true
        dialog.accept()
        compare(quitPresets.names.length, 1)
        compare(quitCommands.calls, 0)
        compare(fenetre.visible, true)
        quitPresets.saved(7, quitPresets.names[0])
        compare(quitCommands.calls, 1)
        quitCommands.ack(true, "")
        tryCompare(fenetre, "visible", false)
    }
    function test_quitterParLeMenuSansPreset() {
        quitCommands.calls = 0
        fenetre.engineCommands = quitCommands
        verify(findChild(fenetre, "app-quit"))
        fenetre.askQuit()
        const dialog = findChild(fenetre, "quit-dialog")
        tryCompare(dialog, "opened", true)
        dialog.accept()
        compare(quitCommands.calls, 1)
        quitCommands.ack(true, "")
        tryCompare(fenetre, "visible", false)
    }
    function test_moteurRetrouve() {
        quitCommands.calls = 0
        fenetre.ownsService = false
        fenetre.engineCommands = quitCommands
        const banner = findChild(fenetre, "recovered-engine")
        verify(!banner.visible)
        fenetre.reusedService = true
        tryCompare(banner, "visible", true)
        mouseClick(findChild(banner, "keep-engine"))
        tryCompare(banner, "visible", false)
        compare(quitCommands.calls, 0)
        fenetre.reusedService = true
        const stop = findChild(banner, "stop-recovered")
        tryCompare(stop, "visible", true)
        mouseClick(stop)
        compare(quitCommands.calls, 0)
        mouseClick(stop)
        compare(quitCommands.calls, 1)
        quitCommands.ack(true, "")
        tryCompare(banner, "visible", false)
        verify(fenetre.visible)
    }
    function test_serviceExterne_data() {
        return [{tag: "menu", menu: true}, {tag: "fenêtre", menu: false}]
    }
    function test_serviceExterne(data) {
        quitCommands.calls = 0
        fenetre.engineCommands = quitCommands
        fenetre.ownsService = false
        if (data.menu) fenetre.confirmQuit()
        else fenetre.close()
        compare(quitCommands.calls, 0)
        tryCompare(fenetre, "visible", false)
    }
    function test_quitterAttendArretConfirme() {
        quitCommands.calls = 0
        fenetre.engineCommands = quitCommands
        fenetre.close()
        compare(fenetre.visible, true)
        compare(quitCommands.calls, 1)
        fenetre.close()
        compare(quitCommands.calls, 1)
        quitCommands.ack(true, "")
        tryCompare(fenetre, "visible", false)
    }
    function test_quitterRefusGardeFenetre() {
        quitCommands.calls = 0
        fenetre.engineCommands = quitCommands
        fenetre.close()
        quitCommands.ack(false, "Arrêt refusé")
        compare(fenetre.visible, true)
        compare(fenetre.quitError, "Arrêt refusé")
        const dialog = findChild(fenetre, "quit-error")
        tryCompare(dialog, "opened", true)
        dialog.close()
        fenetre.close()
        compare(quitCommands.calls, 2)
        quitCommands.ack(true, "")
        tryCompare(fenetre, "visible", false)
    }
    function test_quitterAttendTransition() {
        const state = JSON.parse(JSON.stringify(stateFixture))
        state.engine.status = "starting"
        testBridge.applyState(state)
        quitCommands.calls = 0
        fenetre.engineCommands = quitCommands
        fenetre.close()
        compare(quitCommands.calls, 0)
        compare(fenetre.visible, true)
        state.engine.status = "running"
        testBridge.applyState(state)
        tryCompare(quitCommands, "calls", 1)
        quitCommands.ack(true, "")
        tryCompare(fenetre, "visible", false)
    }

    function test_barreCommuneEtroite() {
        demarrerPriseSimulee()
        const barre = findChild(fenetre, "engine-bar")
        barre.width = 355
        const bouton = findChild(barre, "bar-recording-stop")
        tryVerify(() => bouton.visible && bouton.enabled && bouton.width > 0)
        waitForRendering(bouton)
        compare(barre.width, 355)
        const p = bouton.mapToItem(barre, 0, 0)
        verify(p.x >= 0 && p.x + bouton.width <= 355)
        verify(p.y >= 0 && p.y + bouton.height <= barre.height)
        mouseClick(bouton)
        compare(api.mutations, ["/api/recording/stop"])
    }
    function test_sessionRender() {
        const etat = JSON.parse(JSON.stringify(stateFixture))
        etat.engine.status = "running"
        testBridge.applyState(etat)
        fenetre.choisir(fenetre.onglets.indexOf("Session"))
        const link = findChild(fenetre, "session-render")
        tryCompare(link, "visible", true)
        verify(link.enabled)
        link.clicked()
        tryCompare(fenetre, "onglet", 1)
        const dialog = findChild(fenetre, "master-render-dialog")
        tryCompare(dialog, "visible", true)
        verify(!findChild(dialog, "start-master-render").enabled)
        dialog.close()
        compare(api.mutations, [])
    }
    function test_flecheAfficheCouloirs() {
        compare(fenetre.onglets.slice(0, 2), ["Mixage", "Couloirs"])
        const mixage = chercher(fenetre.header, item => item.text === "Mixage" && item.checkable)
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
    QtObject {
        id: takeActions
        function recordLaneStep(lane,step,start,offline,owner,done) {
            api.mutations.push([lane,step,start,offline].join("/"))
            done({}, "")
        }
    }
    function test_masterRender() {
        fenetre.processingResources = takeActions
        const etat = JSON.parse(JSON.stringify(stateFixture))
        etat.engine.masterRenderLane = "music"
        etat.engine.masterRenderProgress = {stage:"convert", percent:42, remaining:12}
        etat.engine.runningLaneTakes = [{laneId:"music",stepId:"live",name:"music.wav"}]
        etat.recording = {state:"paused",recordedSeconds:1,sampleFormat:"float"}
        testBridge.applyState(etat)
        const lock = findChild(fenetre,"master-render-lock")
        tryCompare(lock,"visible",true)
        compare(lock.modality,Qt.ApplicationModal)
        compare(lock.phase,"Interpolation")
        compare(lock.progress.percent,42)
        compare(findChild(lock,"master-render-progress").value,0.42)
        compare(lock.progress.remaining,12)
        verify(findChild(lock,"cancel-master-render").enabled)
        findChild(lock,"master-render-panic").clicked()
        tryCompare(api,"mutations",["/api/processing/panic"])
        const stopLane = findChild(lock,"render-lane-recording-stop")
        verify(stopLane.visible && stopLane.enabled)
        compare(stopLane.text, "Arrêter la prise du couloir")
        compare(findChild(lock,"render-master-recording-stop").text, "Arrêter la prise Master")
        stopLane.clicked()
        findChild(lock,"render-master-recording-stop").clicked()
        tryCompare(api,"mutations",["/api/processing/panic","music/live/false/false","/api/recording/stop"])
        etat.engine.runningLaneTakes = []
        testBridge.applyState(etat)
        tryCompare(stopLane,"visible",false)
        verify(lock.visible)
        testBridge.applyState(stateFixture)
        tryCompare(lock,"visible",false)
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
    function test_barreUniqueAuClavier_data() {
        return [{tag: "1280", largeur: 1280}, {tag: "1440", largeur: 1440}]
    }
    // Sortie du lot 4 : PANIC, action principale et arrêt de prise visibles et activables au clavier.
    function test_barreUniqueAuClavier(data) {
        demarrerPriseSimulee()
        fenetre.width = data.largeur
        const barre = fenetre.header
        compare(barre.objectName, "engine-bar")
        const panic = findChild(barre, "bar-panic")
        const stop = findChild(barre, "bar-recording-stop")
        const principale = findChild(barre, "bar-primary-action")
        function tient(commande) {
            const gauche = commande.mapToItem(fenetre.contentItem, 0, 0).x
            return commande.visible && commande.enabled && commande.activeFocusOnTab && gauche >= 0
                && commande.mapToItem(fenetre.contentItem, commande.width, 0).x <= fenetre.width
        }
        for (let i = 0; i < fenetre.familles.length; i++) {
            fenetre.choisir(i)
            const commandes = [panic, stop]
            if (principale.visible) commandes.push(principale)
            for (const commande of commandes)
                tryVerify(() => tient(commande), 500, commande.objectName + " · " + fenetre.onglets[i] + " · " + data.largeur + " px")
        }
        fenetre.choisir(fenetre.onglets.indexOf("Couloirs"))
        tryCompare(principale, "visible", false)
        fenetre.choisir(fenetre.onglets.indexOf("Mixage"))
        tryVerify(() => tient(principale), 500, "Ajouter une source · Mixage")
        principale.forceActiveFocus()
        keyClick(Qt.Key_Space)
        const console = chercher(findChild(fenetre, "console"), item => item.dialog !== undefined && typeof item.sourceAt === "function")
        tryCompare(console.dialog, "opened", true)
        console.dialog.close()
        panic.forceActiveFocus()
        keyClick(Qt.Key_Space)
        stop.forceActiveFocus()
        keyClick(Qt.Key_Space)
        compare(api.mutations, ["/api/processing/panic", "/api/recording/stop"])
    }
    function test_creationEspaceExpliqueNomDejaPris() {
        // Lot 4 : « Créer un espace… » passe du bouton « + » au menu du sélecteur d'espace.
        const nav = fenetre.header
        mouseClick(findChild(nav, "workspace-selector"))
        tryCompare(findChild(nav, "workspace-menu"), "opened", true)
        const nouveau = findChild(nav, "workspace-create")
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

