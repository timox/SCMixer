import SCMixer.Style as Styled
import QtQuick
import SCMixer.Actions
import QtCore
import SCMixer.Settings
import QtQuick.Controls
import QtQuick.Layouts
import "espace"
import "tabs"
import "controls"
import "panels"
import "measures"
import SCMixer.Theme

FenetrePanneaux {
    id: win
    property var analyzerResource: null
    property var recordingResource: null
    property var processingResources: null
    property var sourceCommands: null
    property var apiDescription: null
    property var engineCommands: null
    property var vstInserts: null
    property var dspLibrary: null
    property var engineLog: null
    property var presetsResource: null
    property var physicalOutputs: null
    property bool showCircuitHome: false
    CircuitDialog {
        id: circuitHome
        resource: win.presetsResource
        sources: win.store.sources
        connected: win.client.connected
        physicalOutputs: win.physicalOutputs
        probing: !!win.store.engine?.audioSelection?.probing
        onAudioSettingsRequested: win.ouvrir(enginePane)
        onCircuitRequested: (id, target, name, savedId) => win.editCircuit(id, target, name, savedId)
    }
    CircuitSession {
        id: circuitSessionState
        resource: win.presetsResource
        client: win.client
        modelId: traitements.circuitId
        modelName: traitements.circuitName
        editing: traitements.editing
        onSaved: id => traitements.saveLayout(id)
        onFinished: destination => {
            traitements.closeMap()
            if (win.presetsResource?.portable?.phase) win.presetsResource.dismissPortable()
            if (destination === "quit") {
                win.quitRequested = true
                win.finishQuit()
            } else if (destination === "mixer") traitements.showSession()
            else circuitHome.open()
        }
    }
    Shortcut {
        sequence: StandardKey.Save
        enabled: !!traitements.circuitId && !circuitSessionState.visible && !circuitSessionState.busy && win.client.connected
        onActivated: circuitSessionState.decide("save")
    }
    function editCircuit(id, target, name, savedId = "") {
        if (presetsResource?.portable?.phase) presetsResource.dismissPortable()
        circuitSessionState.openedModel(savedId)
        traitements.openCircuit(id, target, name)
        // Même si un espace personnel contient déjà le panneau, ouvrir la carte dédiée.
        if (!processingPane.flottant) choisir(familles.findIndex(f => f.label === Theme.traitements.label))
        ouvrir(processingPane)
    }
    property var benches: null
    required property var client
    required property var store
    required property var curves
    required property var vasio
    required property var waveformStream

    Rectangle {
        parent: Overlay.overlay
        anchors.fill: parent
        z: 1000
        color: Theme.bgCanvas
        visible: renderLock.visible
    }
    Window {
        id: renderLock
        readonly property var progress: win.store.engine?.masterRenderProgress
        readonly property string phase: ({decode: qsTr("Décodage"), convert: qsTr("Interpolation"),
            render: qsTr("Traitements et Master"), finish: qsTr("Finalisation du WAV")})[progress?.stage] ?? qsTr("Préparation")
        objectName: "master-render-lock"
        transientParent: win
        modality: Qt.ApplicationModal
        flags: Qt.Dialog | Qt.CustomizeWindowHint | Qt.WindowTitleHint
        title: qsTr("Rendu hors ligne")
        color: Theme.bgSurface
        readonly property var takes: win.store.engine?.runningLaneTakes ?? []
        readonly property string sourceLane: win.store.engine?.masterRenderLane ?? ""
        visible: !!sourceLane && win.client.connected
        width: Theme.dialogWidth
        height: lockContent.implicitHeight + 2 * Theme.space6
        onClosing: close => close.accepted = false
        property string failure: ""
        onVisibleChanged: failure = ""
        ColumnLayout {
            id: lockContent
            anchors.fill: parent
            anchors.margins: Theme.space6
            Label {
                text: renderLock.phase + (renderLock.progress ? " · " + renderLock.progress.percent + " %" : "…")
                color: Theme.textStrong
                font.pixelSize: Theme.fontTitle
            }
            ProgressBar {
                objectName: "master-render-progress"
                Layout.fillWidth: true
                Accessible.name: renderLock.phase
                indeterminate: !renderLock.progress
                value: (renderLock.progress?.percent ?? 0) / 100
            }
            Label {
                Layout.fillWidth: true
                visible: !!renderLock.progress?.remaining
                text: qsTr("Fin de cette étape dans environ %1 s").arg(renderLock.progress?.remaining ?? 0)
                color: Theme.textPrimary
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: renderLock.failure || qsTr("Réglages verrouillés et écoute coupée. PANIC maintient la coupure après le rendu. Annuler interrompt le calcul et supprime le WAV temporaire.")
                color: renderLock.failure ? Theme.mute : Theme.textSecondary
            }
            RecordStatus {
                recording: win.store.recording || ({})
                connected: win.client.connected
                buttonName: "render-master-recording-stop"
                stopLabel: qsTr("Arrêter la prise Master")
            }
            RowLayout {
                Layout.fillWidth: true
                visible: renderLock.takes.length > 0
                Styled.ComboBox {
                    id: takeChoice
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Accessible.name: qsTr("Prise de couloir en cours")
                    model: renderLock.takes.map(take => take.name)
                    Styled.ToolTip.visible: hovered || visualFocus
                    Styled.ToolTip.text: currentText
                }
                ActionButton {
                    objectName: "render-lane-recording-stop"
                    text: qsTr("Arrêter la prise du couloir")
                    enabled: !!renderLock.takes[takeChoice.currentIndex]
                    onClicked: {
                        const take = renderLock.takes[takeChoice.currentIndex]
                        win.processingResources.recordLaneStep(take.laneId, take.stepId, false, false, win,
                            (body, error) => renderLock.failure = error || "")
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                ActionButton {
                    objectName: "master-render-panic"
                    text: win.store.engine?.panic ? qsTr("PANIC activé") : qsTr("PANIC")
                    enabled: !win.store.engine?.panic
                    variant: "danger"
                    onClicked: GlobalActions.panic()
                }
                Item { Layout.fillWidth: true }
                ActionButton {
                    objectName: "cancel-master-render"
                    text: qsTr("Annuler le rendu")
                    onClicked: win.processingResources.renderMaster(renderLock.sourceLane, false, {}, win, (body,error) => renderLock.failure = error || "")
                }
            }
        }
    }

    MeasuresContext {
        id: measures
        sources: win.store.sources
        processingScope: traitements.scope
        processingId: traitements.scope === "source" ? traitements.sourceId : traitements.output
    }
    readonly property bool measuresSource: measures.target?.scope === "source"
    readonly property var measuresResource: measures.target ? (measuresSource ? processingResources?.source(measures.target.id)
                                                                             : processingResources?.output(measures.target.id)) : null

    width: 1440
    height: 860
    title: "SCMixer"
    readonly property bool espaceVst: familles[onglet]?.label === Theme.effetsVst.label
    readonly property bool vstEmpile: espaceVst && width < Theme.sidePanelWidth * 2
    readonly property bool mesuresEtroites: espaceMesures && width < Theme.sidePanelWidth * 2
    minimumWidth: Math.max((espaceVst || espaceMesures) ? 320 : 760, zones.SplitView.minimumWidth + 2 * zones.anchors.margins)
    minimumHeight: mesuresEtroites ? 520 : Math.max(520, zones.SplitView.minimumHeight + 2 * zones.anchors.margins
                            + header.height + footer.height)
    panneaux: [consolePane, processingPane, presetsPane, routingPane, enginePane, logPane,
               apiPane, dictionaryPane, outputsPane, recordingPane, spectrumPane, wavePane, responsePane, vstCatalogPane, vstSourcePane, measuredOutputsPane, masterPane]
    readonly property var familles: [Theme.mixage, Theme.traitements, Theme.dictionnaire, Theme.mesures, Theme.session, Theme.diagnostic, Theme.effetsVst]
    readonly property bool espaceMesures: familles[onglet]?.label === Theme.mesures.label
    readonly property bool espaceDiagnostic: familles[onglet]?.label === Theme.diagnostic.label
    property bool diagnosticApi: false
    property bool masterOverview: false
    property var personnalisations: []
    readonly property var onglets: familles.map(f => f.label).concat(personnalisations.map(e => e.nom))
    property int onglet: 0
    readonly property bool personnel: onglet >= familles.length
    readonly property var membres: personnel
        ? panneaux.filter(p => personnalisations[onglet - familles.length]?.panneaux.includes(p.objectName))
        : panneaux.filter(p => p.famille?.label === familles[onglet]?.label
                            && (!espaceMesures || (p === masterPane) === masterOverview))
    property url fichierEspaces: String(StandardPaths.writableLocation(StandardPaths.AppLocalDataLocation)) + "/espaces.ini"
    Settings { id: preferences; location: win.fichierEspaces; category: "Navigation" }
    WorkspaceSettings { id: stockage }
    property var versionLue: []
    property string erreurEspaces: ""

    readonly property var dispositions: new Map()
    property var initiale: null
    function lireDisposition() {
        const hauteurs = {}
        panneaux.forEach(p => hauteurs[p.objectName] = p.SplitView.preferredHeight)
        return {
            ordre: [gauche, droite].map(zone => Array.from(zone.contentChildren, p => p.objectName)),
            largeurs: [gauche.SplitView.preferredWidth, droite.SplitView.preferredWidth],
            hauteurs: hauteurs,
            replies: membres.filter(p => !p.ouvert).map(p => p.objectName)
        }
    }
    function appliquerDisposition() {
        if (!initiale) return
        const saved = dispositions.get(onglets[onglet]) || (personnel && personnalisations[onglet - familles.length]?.disposition)
        const ordre = initiale.ordre.map(zone => zone.slice())
        const valide = saved?.ordre
        if (Array.isArray(valide) && valide.length === 2 && valide.every(Array.isArray)) {
            const connus = new Set(ordre[0].concat(ordre[1]))
            const vus = new Set()
            for (let side = 0; side < 2; side++) {
                ordre[side] = valide[side].filter(id => {
                    if (!connus.has(id) || vus.has(id)) return false
                    vus.add(id)
                    return true
                })
            }
            initiale.ordre.forEach((zone, side) => ordre[side].push(...zone.filter(id => !vus.has(id))))
        }
        ordre.forEach((items, side) => {
            const zone = side === 0 ? gauche : droite
            items.forEach((key, index) => {
                const p = panneaux.find(item => item.objectName === key)
                const occupant = zone.itemAt(index)
                if (p && occupant && occupant !== p) echanger(p, occupant)
            })
        })
        membres.forEach(p => {
            const replies = Array.isArray(saved?.replies) ? saved.replies : (personnel ? [] : initiale.replies)
            if (!p.flottant) p.ouvert = !replies.includes(p.objectName)
        })
        function taille(valeur, defaut) { return Number.isFinite(valeur) && (valeur === -1 || valeur >= 0) ? valeur : defaut }
        gauche.SplitView.preferredWidth = taille(saved?.largeurs?.[0], espaceDiagnostic ? Theme.diagnosticEngineColumn : initiale.largeurs[0])
        droite.SplitView.preferredWidth = taille(saved?.largeurs?.[1], (espaceVst || espaceMesures) ? Theme.sidePanelWidth : initiale.largeurs[1])
        panneaux.forEach(p => p.SplitView.preferredHeight =
            taille(saved?.hauteurs?.[p.objectName], initiale.hauteurs[p.objectName]))
    }
    function choisir(index) {
        if (index === onglet || index < 0 || index >= onglets.length) return
        dispositions.set(onglets[onglet], lireDisposition())
        if (personnel) enregistrerEspaces()
        onglet = index
        appliquerDisposition()
    }
    property bool ownsService: true
    property bool reusedService: false
    property bool quitRequested: false
    property bool stopForQuitPending: false
    property bool quitConfirmed: false
    property string quitError: ""
    function finishQuit() {
        if (!quitRequested || stopForQuitPending) return
        if (!ownsService) {
            close()
            return
        }
        const status = store?.engine?.status
        if (["starting", "restoring", "stopping"].includes(status)) return
        if (status === "stopped") {
            quitConfirmed = true
            close()
            return
        }
        stopForQuitPending = true
        engineCommands.stop(win, (ok, error) => {
            stopForQuitPending = false
            if (ok) {
                quitConfirmed = true
                close()
            } else {
                quitRequested = false
                quitError = error || qsTr("L’arrêt de SuperCollider n’a pas été confirmé.")
                quitErrorDialog.open()
            }
        })
    }
    Connections {
        target: win.store
        function onEngineChanged() {
            if (["stopped", "failed"].includes(win.store.engine.status)) win.reusedService = false
            if (win.quitRequested) Qt.callLater(win.finishQuit)
        }
    }
    Styled.Dialog {
        id: quitErrorDialog
        objectName: "quit-error"
        parent: Overlay.overlay
        anchors.centerIn: parent
        title: qsTr("Arrêt de SuperCollider impossible")
        help: qsTr("SCMixer reste ouvert. Corrigez le problème puis réessayez de quitter.")
        contentItem: Label {
            text: win.quitError
            color: Theme.textPrimary
            wrapMode: Text.Wrap
        }
    }
    // « Quitter » : la session courante est déjà conservée par le moteur (rechargée au démarrage) ; on peut
    // en plus l'enregistrer comme preset. Puis arrêt de SuperCollider, fermeture de l'interface, et arrêt du
    // service Node par main.cpp quand c'est l'interface qui l'a lancé.
    function askQuit() {
        if (traitements.circuitId) return circuitSessionState.ask("quit")
        quitPresetName.text = qsTr("Fermeture du %1").arg(new Date().toLocaleString(Qt.locale("fr_FR"), "d MMMM yyyy HH:mm"))
        quitSavePreset.checked = false
        quitDialog.open()
    }
    property var quitPresetTicket: 0
    function confirmQuit() {
        if (quitSavePreset.checked && presetsResource && quitPresetName.text.trim()) {
            quitPresetTicket = presetsResource.save(quitPresetName.text.trim())
            if (quitPresetTicket) return
        }
        quitRequested = true
        finishQuit()
    }
    Connections {
        target: win.presetsResource
        ignoreUnknownSignals: true
        function onProbesLoaded(probes) { traitements.restoreProbes(probes) }
        function onSaved(request, name) {
            if (!win.quitPresetTicket || request !== win.quitPresetTicket) return
            win.quitPresetTicket = 0
            win.quitRequested = true
            win.finishQuit()
        }
        function onErrorChanged() {
            if (!win.quitPresetTicket || !win.presetsResource.error) return
            win.quitPresetTicket = 0
            win.quitError = qsTr("Preset non enregistré : %1").arg(win.presetsResource.error)
            quitErrorDialog.open()
        }
    }
    Shortcut {
        sequence: StandardKey.Quit
        context: Qt.ApplicationShortcut
        autoRepeat: false
        onActivated: win.askQuit()
    }
    Styled.Dialog {
        id: quitDialog
        objectName: "quit-dialog"
        parent: Overlay.overlay
        anchors.centerIn: parent
        title: qsTr("Quitter SCMixer")
        standardButtons: Dialog.Ok | Dialog.Cancel
        onAccepted: win.confirmQuit()
        ColumnLayout {
            spacing: Theme.space2
            Label {
                Layout.maximumWidth: Theme.laneMapMenuWidth * 2
                text: win.ownsService
                    ? qsTr("La session en cours est conservée et rechargée au prochain démarrage. SuperCollider puis le moteur seront arrêtés.")
                    : qsTr("Seule la fenêtre sera fermée. Le moteur et SuperCollider resteront dans leur état actuel.")
                color: Theme.textSecondary
                wrapMode: Text.Wrap
            }
            Styled.CheckBox {
                id: quitSavePreset
                objectName: "quit-save-preset"
                text: qsTr("Enregistrer aussi comme preset")
                enabled: !!win.presetsResource
            }
            Styled.TextField {
                id: quitPresetName
                objectName: "quit-preset-name"
                Layout.fillWidth: true
                enabled: quitSavePreset.checked
                Accessible.name: qsTr("Nom du preset")
            }
        }
    }
    onClosing: event => {
        if (traitements.circuitId) {
            event.accepted = false
            circuitSessionState.ask("quit")
            return
        }
        if (ownsService && engineCommands && !quitConfirmed && store?.engine?.status !== "stopped") {
            event.accepted = false
            quitRequested = true
            finishQuit()
            return
        }
        if (personnel) {
            dispositions.set(onglets[onglet], lireDisposition())
            enregistrerEspaces()
        }
    }
    function enregistrerEspaces(liste = personnalisations) {
        const saved = liste.map(e => Object.assign({}, e, {disposition: dispositions.get(e.nom) || e.disposition}))
        const prochaine = JSON.parse(JSON.stringify(saved))
        erreurEspaces = stockage.merge(fichierEspaces, versionLue, prochaine)
        if (!erreurEspaces) versionLue = prochaine
        return !erreurEspaces
    }
    function configurer(nom, ids, modifier) {
        const list = personnalisations.slice()
        const entry = {nom: nom.trim(), panneaux: ids}
        if (!entry.nom || !ids.length || onglets.some((n, i) => n.toLowerCase() === entry.nom.toLowerCase() && !(modifier && i === onglet))) return false
        if (modifier) {
            const old = onglets[onglet]
            const saved = lireDisposition()
            entry.disposition = saved
            list[onglet - familles.length] = entry
            dispositions.set(old, saved)
            if (!enregistrerEspaces(list)) return false
            dispositions.delete(old)
            personnalisations = list
            dispositions.set(entry.nom, saved)
            appliquerDisposition()
        } else {
            if (personnel) dispositions.set(onglets[onglet], lireDisposition())
            list.push(entry)
            if (!enregistrerEspaces(list)) return false
            personnalisations = list
            choisir(onglets.length - 1)
        }
        return true
    }
    function supprimerEspace() {
        if (!personnel) return
        const nom = onglets[onglet]
        const restants = personnalisations.filter(e => e.nom !== nom)
        if (!enregistrerEspaces(restants)) return false
        onglet = 0
        personnalisations = restants
        dispositions.delete(nom)
        appliquerDisposition()
        return true
    }
    function chargerEspaces() {
        const nomCourant = onglets[onglet]
        try {
            preferences.sync()
            const stored = JSON.parse(preferences.value("espaces", "[]"))
            if (Array.isArray(stored)) {
                const noms = new Set()
                personnalisations.forEach(e => dispositions.delete(e.nom))
                versionLue = stored.filter(e => {
                    const nom = typeof e?.nom === "string" ? e.nom.trim().toLowerCase() : ""
                    if (!nom || noms.has(nom) || !Array.isArray(e.panneaux)
                        || !e.panneaux.some(id => panneaux.some(p => p.objectName === id))) return false
                    noms.add(nom)
                    return true
                })
                // Garder les clés d’origine pour la fusion avec les autres fenêtres.
                // Réserver aussi les noms personnels avant de choisir un suffixe libre.
                const reserves = new Set(familles.map(f => f.label.toLowerCase()))
                personnalisations = versionLue.map(e => {
                    const base = e.nom.trim()
                    if (!reserves.has(base.toLowerCase())) return e
                    let nom = base + " (personnel)"
                    let numero = 2
                    while (noms.has(nom.toLowerCase()) || reserves.has(nom.toLowerCase()))
                        nom = base + " (personnel " + numero++ + ")"
                    noms.add(nom.toLowerCase())
                    return Object.assign({}, e, {nom: nom})
                })
                onglet = Math.max(0, onglets.indexOf(nomCourant))
                erreurEspaces = ""
            } else {
                erreurEspaces = "La liste des espaces enregistrés est illisible."
            }
        } catch (error) { erreurEspaces = "La liste des espaces enregistrés est illisible." }
        appliquerDisposition()
    }
    Component.onCompleted: {
        initiale = lireDisposition()
        // Chaque famille présente ses outils dès son ouverture, sauf le routage secondaire du mix.
        initiale.replies = ["routing"]
        chargerEspaces()
        if (showCircuitHome) circuitHome.open()
    }
    function ouvrir(panneau) {
        if ((!personnel || !membres.includes(panneau)) && !panneau.flottant && panneau.famille?.label === Theme.mesures.label)
            masterOverview = panneau === masterPane
        if (!panneau.flottant && !membres.includes(panneau))
            choisir(familles.findIndex(f => f.label === panneau.famille.label))
        if (espaceDiagnostic && !panneau.flottant) diagnosticApi = panneau === apiPane
        panneau.ouvert = true
        if (panneau.flottant) {
            panneau.fenetreFlottante.raise()
            panneau.fenetreFlottante.requestActivate()
        }
    }
    function afficherTraitements(cible, sortie, stage) {
        ouvrir(processingPane)
        traitements.focusTarget(cible, sortie, stage)
    }
    function afficherInsert(sourceId, instanceId) {
        ouvrir(vstSourcePane)
        vstSource.show(sourceId, instanceId)
    }
    function capturePage(index) {
        const target = panneaux[index]
        ouvrir(target)
        membres.forEach(p => p.ouvert = p === target || (target === consolePane && p === outputsPane) || (target === enginePane && p === logPane))
    }

    function captureMeasures() {
        ouvrir(wavePane)
        ouvrir(responsePane)
        ouvrir(spectrumPane)
        ouvrir(measuredOutputsPane)
    }
    function captureMasterOverview() { ouvrir(masterPane) }

    menuBar: null
    readonly property string familleCourante: personnel ? "" : familles[onglet]?.label ?? ""

    Shortcut {
        sequence: "Ctrl+Esc"
        context: Qt.ApplicationShortcut
        autoRepeat: false
        enabled: win.client.connected && win.store.engine.status === "running"
        onActivated: GlobalActions.panic()
    }
    Shortcut {
        sequence: "Ctrl+Shift+R"
        context: Qt.ApplicationShortcut
        autoRepeat: false
        enabled: win.client.connected && ["recording","paused"].includes(win.store.recording.state)
        onActivated: GlobalActions.stopRecording()
    }

    header: EngineBar {
        id: commonBar
        reusedService: win.reusedService
        onServiceKept: win.reusedService = false
        notifications: win.engineLog
        recordingResource: win.recordingResource
        objectName: "engine-bar"
        commands: win.engineCommands
        store: win.store
        connected: win.client.connected
        settingsMenu: navigation.panneauxMenu
        primaryText: win.familleCourante === Theme.mixage.label ? qsTr("Ajouter une source") : ""
        primaryEnabled: win.client.connected && !!primaryText
        onPrimaryTriggered: {
            if (win.familleCourante !== Theme.mixage.label) return
            win.ouvrir(consolePane)
            consoleTab.dialog.openFor(null)
        }
        workspaceError: win.erreurEspaces
        onInspectInsert: (sourceId, instanceId) => win.afficherInsert(sourceId, instanceId)
        OngletsEspaces {
            id: navigation
            mixer: win
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            circuitOpen: !!traitements.circuitId
            onAudioSettingsRequested: win.ouvrir(enginePane)
            onFamilyRequested: index => {
                const label = win.familles[index]?.label
                const panel = label === Theme.traitements.label ? processingPane
                            : label === Theme.session.label ? presetsPane : null
                if (!circuitOpen || !panel || !panel.flottant) win.choisir(index)
                if (circuitOpen && panel) win.ouvrir(panel)
            }
        }
    }
    footer: StatusBar {
        objectName: "status-bar"
        store: win.store
        connected: win.client.connected
        connecting: win.client.connecting
        connectionError: win.client.connectionError
        onReconnectRequested: win.client.start()
        counters: {
            if (win.familleCourante === Theme.mixage.label)
                return win.store.sources.count === 1 ? qsTr("1 source") : qsTr("%1 sources").arg(win.store.sources.count)
            if (win.espaceMesures) return win.masterOverview ? "Master" : measures.target?.label || ""
            const ws = traitements?.workspace
            if (win.familleCourante !== Theme.traitements.label || !ws || !traitements.settingsVisible) return ""
            const target = ws.isSource ? [ws.source?.displayName || ws.source?.name,ws.target].filter(Boolean).join(" · ") : ws.target
            const stage = ws.chain.find(entry => entry.stage === (ws.pickedStage || ws.selectedStage))
            return [target,stage?.label].filter(Boolean).join(" › ")
        }
        // Couleurs de la mini-chaîne des tranches (StripChainMap, ChainStage).
        legend: win.familleCourante === Theme.mixage.label
            ? [{label: qsTr("Actif"), color: Theme.ok}, {label: qsTr("Contourné"), color: Theme.textMuted}, {label: qsTr("Modèle non confirmé"), color: Theme.warn}] : []
    }

    RowLayout {
        id: measureNavigation
        visible: win.espaceMesures
        anchors.left: parent.left
        anchors.leftMargin: Theme.graphFramePadding
        ActionButton {
            text: qsTr("Mesures par cible")
            checked: !win.masterOverview
            onClicked: win.ouvrir(wavePane)
        }
        ActionButton {
            objectName: "show-master-overview"
            text: qsTr("Vue Master")
            checked: win.masterOverview
            onClicked: win.ouvrir(masterPane)
        }
    }
    GridLayout {
        id: measuresHeader
        anchors.top: measureNavigation.bottom
        columns: win.mesuresEtroites ? 2 : 5
        visible: win.espaceMesures && !win.masterOverview
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: Theme.graphFramePadding
        Label { text: qsTr("Cible") }
        Styled.ComboBox {
            objectName: "measures-target"
            Accessible.name: qsTr("Cible des mesures")
            model: measures.choices
            textRole: "label"
            currentIndex: measures.choices.indexOf(measures.target)
            enabled: !measures.followProcessing
            onActivated: index => {
                measures.selectedScope = measures.choices[index].scope
                measures.selectedId = measures.choices[index].id
            }
        }
        Label {
            text: [measures.target?.id, measures.target?.width ? (measures.target.width === 1 ? qsTr("1 canal") : qsTr("%1 canaux").arg(measures.target.width)) : ""].filter(Boolean).join(" · ")
            color: Theme.textSecondary
        }
        ToggleSwitch {
            objectName: "measures-follow"
            label: qsTr("Suivre la sélection des couloirs")
            checked: measures.followProcessing
            onToggled: value => measures.followProcessing = value
        }
        Label {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideRight
            Layout.columnSpan: win.mesuresEtroites ? 2 : 1
            visible: !win.mesuresEtroites || !!measuredResponse.stageSummary
            text: measuredResponse.stageSummary ? qsTr("Chaîne : %1").arg(measuredResponse.stageSummary) : ""
            color: Theme.textSecondary
        }
    }

    RowLayout {
        id: diagnosticNavigation
        visible: win.espaceDiagnostic
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.leftMargin: Theme.graphFramePadding
        ActionButton {
            objectName: "diagnostic-engine-view"
            label: qsTr("Moteur et journal")
            checked: !win.diagnosticApi
            onClicked: win.diagnosticApi = false
        }
        ActionButton {
            objectName: "diagnostic-api-view"
            label: apiTab.document.openapi ? qsTr("API · %1").arg(apiTab.operations.length) : qsTr("API")
            checked: win.diagnosticApi
            onClicked: win.diagnosticApi = true
        }
    }

    Flickable {
        id: measureViewport
        objectName: "measures-scroll"
        anchors.fill: parent
        anchors.topMargin: (measureNavigation.visible ? measureNavigation.height : 0)
                           + (measuresHeader.visible ? measuresHeader.implicitHeight + Theme.graphFramePadding : 0)
                           + (diagnosticNavigation.visible ? diagnosticNavigation.implicitHeight : 0)
        contentWidth: width
        contentHeight: win.mesuresEtroites && !win.masterOverview ? Math.max(height, Theme.measuresWaveHeight + 2 * Theme.responseHeight + 180) : height
        interactive: win.mesuresEtroites && !win.masterOverview
        flickableDirection: Flickable.VerticalFlick
        clip: true
        ScrollBar.vertical: ScrollBar { policy: win.mesuresEtroites ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }
    }
    Zone {
        id: zones
        parent: measureViewport.contentItem
        orientation: (win.vstEmpile || win.mesuresEtroites) ? Qt.Vertical : Qt.Horizontal
        anchors.fill: parent
        anchors.margins: Theme.responseInset
        Zone {
            id: gauche
            orientation: Qt.Vertical
            visible: win.transfert || Array.from(contentChildren).some(p => p.ancre)
            SplitView.fillHeight: win.vstEmpile || win.mesuresEtroites
            SplitView.fillWidth: !win.espaceDiagnostic || win.diagnosticApi
            SplitView.minimumWidth: Math.max(250, minimum(true))
            Panneau {
                id: masterPane
                objectName: "master-overview"
                dansOnglet: win.membres.includes(this)
                famille: Theme.mesures
                titre: qsTr("Vue Master")
                SplitView.fillHeight: true
                Loader {
                    anchors.fill: parent
                    active: masterPane.ancre || masterPane.flottant && masterPane.ouvert
                    sourceComponent: MasterOverview {
                        store: win.store
                        connected: win.client.connected
                        target: win.processingResources?.output("master") || null
                        analyzer: win.analyzerResource
                        heldPeaks: spectrum.held.mid || []
                        selectedStage: traitements?.workspace?.target === "master"
                            ? traitements.workspace.pickedStage || traitements.workspace.selectedStage : ""
                        recorder: win.recordingResource
                        onStagePicked: stage => win.afficherTraitements("master", true, stage)
                    }
                }
            }
            Panneau {
                id: consolePane
                objectName: "console"
                dansOnglet: win.membres.includes(this)
                famille: Theme.mixage
                titre: "Console"
                SplitView.fillHeight: true
                ConsoleTab {
                    id: consoleTab
                    dspLibrary: win.dspLibrary
                    sourceCommands: win.sourceCommands
                    processingResources: win.processingResources
                    anchors.fill: parent
                    client: win.client
                    store: win.store
                    enabled: win.client.connected
                    includeOutputs: false
                    // Hors espace personnel, « Ajouter une source » est l'action principale de la barre.
                    addVisible: win.personnel
                    onProcessingRequested: (id,stage) => win.afficherTraitements(id, false, stage)
                    onOutputProcessingRequested: (name,stage) => win.afficherTraitements(name, true, stage)
                }
            }
            Panneau {
                id: processingPane
                objectName: "stage-editor"
                dansOnglet: win.membres.includes(this)
                famille: Theme.traitements
                titre: traitements.circuitId ? qsTr("Carte des circuits") : qsTr("Couloirs")
                ouvert: false
                SplitView.preferredHeight: 450
                ProcessingTab {
                    dspLibrary: win.dspLibrary
                    vstCatalog: win.vstInserts?.catalog || null
                    vstInserts: win.vstInserts
                    id: traitements
                    sourceCommands: win.sourceCommands
                    processingResources: win.processingResources
                    presetsResource: win.presetsResource
                    objectName: "processing"
                    anchors.fill: parent
                    client: win.client
                    store: win.store
                    enabled: win.client.connected
                    curves: win.curves
                    waveformStream: win.waveformStream
                    inlineMeasures: false
                    circuitSession: circuitSessionState
                    onCircuitHomeRequested: circuitHome.open()
                }
            }
            Panneau {
                id: vstCatalogPane
                objectName: "vst-catalog"
                dansOnglet: win.membres.includes(this)
                famille: Theme.effetsVst
                titre: qsTr("Catalogue des effets")
                SplitView.fillHeight: true
                outilsEntete: vstCatalogue.externalHeader ? vstCatalogue.headerTools : null
                VstCatalogTab {
                    id: vstCatalogue
                    externalHeader: width >= Theme.graphCompactWidth
                    anchors.fill: parent
                    client: win.client
                    catalog: win.vstInserts?.catalog || null
                    sourceName: vstSource.sourceName
                    insertionProblem: vstSource.insertionProblem
                    selectedPath: vstSource.selectedPath
                    onEffectChosen: path => vstSource.chooseEffect(path)
                    onInsertRequested: path => vstSource.insertEffect(path)
                }
            }
            Panneau {
                id: presetsPane
                objectName: "presets"
                dansOnglet: win.membres.includes(this)
                famille: Theme.session
                titre: traitements.circuitId ? qsTr("Session") : qsTr("Sessions enregistrées")
                ouvert: false
                PresetsTab {
                    anchors.fill: parent
                    readProbes: () => traitements.modelProbes()
                    resource: win.presetsResource
                    sources: win.store.sources
                    circuitId: traitements.circuitId
                    circuitName: traitements.circuitName
                    circuitSession: circuitSessionState
                    enabled: win.client.connected
                    running: win.store.engine.status === "running"
                    onCircuitRequested: (id, target, name) => {
                        if (traitements.circuitId) win.ouvrir(processingPane)
                        else circuitHome.reopen(id)
                    }
                    onRenderRequested: { win.ouvrir(processingPane); traitements.requestMap("render", "") }
                }
            }
            Panneau {
                id: routingPane
                objectName: "routing"
                dansOnglet: win.membres.includes(this)
                famille: Theme.mixage
                titre: "Routage"
                ouvert: false
                RoutingTab { anchors.fill: parent; store: win.store; client: win.client; vasio: win.vasio; physical: win.physicalOutputs; enabled: win.client.connected }
            }
            Panneau {
                id: wavePane
                objectName: "wave"
                dansOnglet: win.membres.includes(this)
                titreMenu: "Onde avant / après"
                famille: Theme.mesures
                titre: qsTr("Onde avant / après · Suit la cible")
                sousTitre: win.measuresSource ? measuredWave.subtitle : measures.target?.label || ""
                ouvert: true
                SplitView.preferredHeight: Theme.measuresWaveHeight
                SplitView.minimumHeight: win.espaceMesures ? Theme.measuresWaveHeight : 88
                SplitView.maximumHeight: win.espaceMesures ? Theme.measuresWaveHeight : Infinity
                ColumnLayout {
                    id: waveContents
                    anchors.fill: parent
                    Label {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        visible: !win.measuresSource
                        text: qsTr("L’onde n’est disponible que pour les sources.")
                    }
                    WaveformPanel {
                        id: measuredWave
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        visible: win.measuresSource
                        source: measures.source
                        dspTarget: win.measuresResource
                        waveformStream: win.waveformStream
                        canAcquire: win.client.connected && win.store.engine.status === "running"
                        stretch: true
                    }
                }
            }
            Panneau {
                id: responsePane
                objectName: "response"
                dansOnglet: win.membres.includes(this)
                titreMenu: "Réponse en fréquence"
                famille: Theme.mesures
                hauteurCompacte: measuredResponse.expanded ? -1 : measuredResponse.implicitHeight
                titre: qsTr("Réponse en fréquence · Suit la cible")
                sousTitre: [measures.target?.label, measuredResponse.scaleDescription].filter(Boolean).join(" · ")
                ouvert: true
                SplitView.fillHeight: true
                SplitView.preferredHeight: 270
                ResponsePanel {
                    id: measuredResponse
                    objectName: "measures-response"
                    anchors.fill: parent
                    target: win.measuresResource
                    isSource: win.measuresSource
                    disclosure: !win.espaceMesures
                    trackContext: win.espaceMesures && !win.masterOverview
                    running: win.client.connected && win.store.engine.status === "running"
                    targetLabel: measures.target?.label || ""
                    previewOverrides: measures.target?.scope === traitements.scope && measures.target?.id === measures.processingId
                                      ? traitements.workspace.pagePreviewOverrides() : ({})
                }
            }
            Panneau {
                id: dictionaryPane
                objectName: "dictionary"
                dansOnglet: win.membres.includes(this)
                famille: Theme.dictionnaire
                titre: famille.label
                DspDictionaryTab {
                    id: dictionary
                    startEngineAction: QtObject {
                        readonly property bool enabled: commonBar.connected && commonBar.canStart && !!commonBar.commands
                        function trigger() { if (enabled) commonBar.lifecycle("start") }
                    }
                    store: win.store
                    anchors.fill: parent
                    parameters: win.store.parameters
                    dspLibrary: win.dspLibrary
                }
                Connections {
                    target: win.dspLibrary
                    ignoreUnknownSignals: true
                    function onSheetRequested(payload) {
                        for (let item = payload.origin; item; item = item.parent) {
                            if (item === traitements.workspace) {
                                traitements.workspace.openSheet(payload)
                                return
                            }
                        }
                        win.choisir(win.onglets.indexOf(Theme.dictionnaire.label))
                        dictionaryPane.ouvert = true
                        dictionary.openStage(payload)
                    }
                }
            }
            Panneau {
                id: enginePane
                objectName: "engine"
                dansOnglet: win.membres.includes(this) && (!win.espaceDiagnostic || !win.diagnosticApi)
                famille: Theme.diagnostic
                titre: "Moteur"
                ouvert: false
                EngineTab {
                    onJournalRequested: message => { win.ouvrir(logPane); diagnosticJournal.showMessage(message) }
                    onLanesRequested: { win.ouvrir(processingPane); if (traitements.showSession()) traitements.closeInspector() }
                    notifications: win.engineLog; commands: win.engineCommands; benches: win.benches; anchors.fill: parent; store: win.store; enabled: win.client.connected }
            }
            Panneau {
                id: apiPane
                objectName: "api"
                dansOnglet: win.membres.includes(this) && (!win.espaceDiagnostic || win.diagnosticApi)
                famille: Theme.diagnostic
                titre: "API"
                ouvert: false
                ApiTab { id: apiTab; anchors.fill: parent; resource: win.apiDescription; connected: win.client.connected }
            }
        }
        Zone {
            id: droite
            SplitView.fillWidth: win.espaceDiagnostic && !win.diagnosticApi
            SplitView.preferredHeight: win.mesuresEtroites ? Theme.responseHeight + 154 : win.vstEmpile ? zones.height / 2 : -1
            orientation: Qt.Vertical
            visible: win.transfert || Array.from(contentChildren).some(p => p.ancre)
            SplitView.preferredWidth: 355
            SplitView.minimumWidth: Math.max(215, minimum(true))
            Panneau {
                id: outputsPane
                objectName: "outputs"
                dansOnglet: win.membres.includes(this)
                famille: Theme.mixage
                SplitView.minimumWidth: Math.ceil(outputRow.implicitWidth) + 8
                titre: "Sorties · Master et Cue"
                SplitView.fillHeight: true
                Flickable {
                    id: outputScroll
                    anchors.fill: parent
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: Styled.ScrollBar {}
                    ScrollBar.horizontal: Styled.ScrollBar {}
                    contentWidth: Math.max(width, outputRow.implicitWidth)
                    contentHeight: Math.max(height, outputRow.Layout.minimumHeight)
                    RowLayout {
                        id: outputRow
                        width: outputScroll.contentWidth
                        height: outputScroll.contentHeight
                        Repeater {
                            model: ["master", "cue"]
                            OutputStrip {
                                dspLibrary: win.dspLibrary
                                required property string modelData
                                Layout.fillHeight: true
                                Layout.fillWidth: true
                                resource: win.processingResources?.output(modelData) || null
                                store: win.store
                                enabled: win.client.connected
                                Layout.minimumHeight: minimumContentHeight
                                output: modelData
                                onProcessingRequested: stage => win.afficherTraitements(modelData, true, stage)
                                onRoutingRequested: win.ouvrir(routingPane)
                            }
                        }
                    }
                }
            }
            Panneau {
                id: spectrumPane
                objectName: "spectrum"
                dansOnglet: win.membres.includes(this)
                famille: Theme.mesures
                hauteurCompacte: spectrum.expanded ? -1 : spectrum.implicitHeight
                titreMenu: qsTr("Spectre Master")
                titre: qsTr("Spectre · Master fixe")
                ouvert: true
                SplitView.fillHeight: true
                AnalyzerPanel {
                    id: spectrum
                    disclosure: !win.espaceMesures
                    expanded: true
                    objectName: "analyzer-panel"
                    anchors.fill: parent
                    resource: win.analyzerResource
                    store: win.store
                    connected: win.client.connected
                }
            }
            Panneau {
                id: measuredOutputsPane
                objectName: "measured-outputs"
                dansOnglet: win.membres.includes(this)
                famille: Theme.mesures
                titreMenu: qsTr("Sorties")
                titre: qsTr("Sorties fixes · Master et Cue")
                SplitView.preferredHeight: 154
                MeasuredOutputs { anchors.fill: parent; store: win.store; running: win.client.connected && win.store.engine.status === "running" }
            }
            Panneau {
                id: vstSourcePane
                objectName: "vst-source"
                dansOnglet: win.membres.includes(this)
                famille: Theme.effetsVst
                titre: qsTr("Inserts par source")
                SplitView.fillHeight: true
                VstSourcePanel {
                    id: vstSource
                    processingResources: win.processingResources
                    anchors.fill: parent
                    client: win.client
                    store: win.store
                    resource: win.vstInserts
                    dspLibrary: win.dspLibrary
                }
            }
            Panneau {
                id: recordingPane
                objectName: "recording"
                dansOnglet: win.membres.includes(this)
                famille: Theme.session
                hauteurCompacte: transport.implicitHeight + 16
                titre: qsTr("Prise du Master en direct")
                ouvert: false
                Flickable {
                    anchors.fill: parent
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: Styled.ScrollBar {}
                    contentWidth: width
                    contentHeight: transport.implicitHeight
                    RecordBar { id: transport; objectName: "record-bar"; width: parent.width; resource: win.recordingResource; store: win.store; connected: win.client.connected }
                }
            }
            Panneau {
                id: logPane
                objectName: "log"
                dansOnglet: win.membres.includes(this) && (!win.espaceDiagnostic || !win.diagnosticApi)
                famille: Theme.diagnostic
                titre: "Journal"
                ouvert: false
                LogTab {
                    id: diagnosticJournal
                    anchors.fill: parent
                    resource: win.engineLog
                    connected: win.client.connected
                    onLaneRequested: lane => { win.ouvrir(processingPane); traitements.requestMap("lane", lane) }
                }
            }
        }
    }
}

