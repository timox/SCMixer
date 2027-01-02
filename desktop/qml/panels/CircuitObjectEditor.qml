pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"
import "../dsp"
import "../tabs/DspDictionary.js" as Dictionary
import "CircuitObjects.js" as Objects
import "LanePresentation.js" as Presentation

// Contract view: the only editable document is the response of the circuit API.
Item {
    id: editor
    required property string modelId
    required property var resources
    required property var client
    required property var parameters
    property var dspLibrary: null
    property var circuit: null
    property bool pending: false
    property string error: ""
    property bool stale: false
    property int eventSeen: -1
    property string selectedId: ""
    property var detail: null
    readonly property bool routingSelected: Objects.routingOwner(circuit,selectedId)
    readonly property bool removableBus: Objects.removableBus(circuit,selectedId)
    readonly property var routeRows: Objects.routes(circuit,selectedId)
    readonly property var routeTargets: Objects.routeTargets(circuit,selectedId)
    property string publication: ""
    property bool showModel: false
    property bool insertionOpen: false
    property var insertionRef: null
    property point objectMenuPosition: Qt.point(0,0)
    property int insertionKind: 0
    readonly property var dryPorts: Objects.dryAnchors(circuit,insertionRef)
    readonly property var insertionKinds: [qsTr("Effet"),qsTr("Répartiteur de fréquences"),qsTr("Wet/Dry"),qsTr("Branches parallèles")]
    readonly property var contextPorts: insertionPorts.filter(port => port.ref.objectId === selectedId)
    readonly property var beforePort: Objects.beforeAnchor(circuit, selectedId)
    FaustCompositionEditor {
        id: composer
        resources: editor.resources
        connected: editor.client?.connected
        onPublished: definition => editor.publication = definition.name + " · " + definition.id
    }
    readonly property bool ready: !!circuit && !pending && !stale && client?.connected
    readonly property var selected: Objects.objects(circuit).find(o => o.id === selectedId)
    readonly property var instance: circuit?.processingGraph.components.find(o => o.id === selectedId)
    readonly property var definition: Objects.definition(circuit, instance)
    readonly property var docStep: definition?.implementation.documentation
    readonly property var sheetDescriptor: instance?.wetDry
        ? parameters?.internalSynthDefs?.["mx_laneSum_{width}"]
        : docStep ? Dictionary.stepDescriptor(parameters, docStep.scope, Object.assign({},docStep,{settings:instance.parameterValues})) : null
    readonly property var insertionPorts: Objects.anchors(circuit)
    readonly property var effects: Objects.effectTree(parameters, Dictionary.categoryLabel)
    property string effectSelection: ""
    property string effectName: ""
    readonly property var linkLanes: Objects.linkLanes(circuit)
    readonly property var hierarchy: Objects.hierarchy(circuit)

    function applyDocument(data) {
        circuit = data
        insertionOpen = false
        insertionMenu.close()
        objectMenu.close()
        effectLibrary.close()
        insertionRef = null
        dry.currentIndex = -1
        routeTarget.currentIndex = -1
        detail = null
        stale = false
        error = ""
    }
    function acceptRead(data, message) {
        pending = false
        if (message || !data || data.id !== modelId) {
            error = message || qsTr("Réponse de circuit absente ou incohérente.")
            stale = true
            return
        }
        if (Number(data.eventRevision) >= eventSeen) {
            eventSeen = Number(data.eventRevision)
            applyDocument(data)
        }
    }
    function commandReply(data, message) {
        pending = false
        if (message || !data || data.id !== modelId) {
            error = message || qsTr("Réponse de circuit absente ou incohérente.")
            return
        }
        // Only the event changes the document. An unchanged revision is a no-op.
        if (Number(data.eventRevision) > eventSeen && data.revision !== circuit?.revision) {
            pending = true
            awaitingEvent = Number(data.eventRevision)
            eventDeadline.start()
        }
    }
    property int awaitingEvent: -1
    Timer {
        id: eventDeadline
        interval: 5000
        onTriggered: {
            editor.pending = false
            editor.awaitingEvent = -1
            editor.stale = true
            editor.error = qsTr("Événement du circuit absent après la commande. Relire explicitement.")
        }
    }
    function read() {
        if (pending || !client?.connected) return
        pending = true
        error = ""
        resources.readCircuit(modelId, editor, acceptRead)
    }
    function command(kind, body) {
        if (!ready) return
        pending = true
        error = ""
        const request = Object.assign({}, body, {revision:circuit.revision})
        if (kind === "insert") resources.insertCircuitComponent(modelId, request, editor, commandReply)
        else if (kind === "edit") resources.editCircuitComponent(modelId, instance.id, request, editor, commandReply)
        else if (kind === "routing") resources.editCircuitRouting(modelId,request,editor,commandReply)
        else if (kind === "remove") resources.removeCircuitComponent(modelId, instance.id, circuit.revision, editor, commandReply)
    }
    function pick(objectId, value) {
        selectedId = objectId || ""
        routeTarget.currentIndex = -1
        detail = value
    }
    function toggleBypass() { if (instance && !instance.sum) command("edit",{bypass:!instance.bypass}) }
    function removeSelected() { if (instance && !instance.sum) command("remove",{}) }
    function moveSelected() { if (instance && !instance.sum && insertionRef) command("edit",{after:insertionRef}) }
    function removeBus() { if (removableBus) command("routing",{type:"removeBus",objectId:selectedId}) }
    function openPortMenu(ref, position) {
        const index = Objects.insertionAnchor(circuit,ref)
        if (!ready || index < 0) return
        insertionRef = ref
        dry.currentIndex = -1
        insertionOpen = false
        insertionMenu.popup(editor,position.x,position.y)
    }
    function chooseInsertion(type) {
        if (!ready || !insertionRef) return
        insertionKind = type
        insertionOpen = true
        if (type === 0) {
            effectSelection = ""
            effectName = ""
            effectLibrary.open()
        }
    }
    function openObjectMenu(id, position) {
        if (!ready) return
        pick(id,null)
        objectMenuPosition = position
        objectMenu.popup(editor,position.x,position.y)
    }
    LaneMapMenu {
        id: insertionMenu
        popupType: Popup.Item
        objectName: "circuit-context-insert"
        LaneMapMenuTitle {
            text: editor.insertionRef ? Objects.endpoint(editor.circuit,editor.insertionRef).label : ""
        }
        LaneMapMenuItem {
            objectName: "circuit-context-effect"
            text: qsTr("Insérer un effet…")
            onTriggered: Qt.callLater(editor.chooseInsertion,0)
        }
        LaneMapMenuItem {
            objectName: "circuit-context-splitter"
            text: qsTr("Répartir les fréquences…")
            onTriggered: editor.chooseInsertion(1)
        }
        LaneMapMenuItem {
            objectName: "circuit-context-wetdry"
            text: qsTr("Ajouter un Wet/Dry…")
            onTriggered: editor.chooseInsertion(2)
        }
        LaneMapMenuItem {
            objectName: "circuit-context-parallel"
            text: qsTr("Créer des branches parallèles…")
            onTriggered: editor.chooseInsertion(3)
        }
    }
    LaneMapMenu {
        id: objectMenu
        popupType: Popup.Item
        objectName: "circuit-context-object"
        LaneMapMenuTitle { text: Objects.name(editor.circuit,editor.selected) }
        LaneMapMenuItem {
            objectName: "circuit-context-before"
            visible: !!editor.beforePort
            text: qsTr("Insérer avant…")
            onTriggered: Qt.callLater(editor.openPortMenu,editor.beforePort,editor.objectMenuPosition)
        }
        Instantiator {
            model: editor.contextPorts
            delegate: LaneMapMenuItem {
                required property var modelData
                text: qsTr("Insérer après · %1…").arg(modelData.label)
                onTriggered: Qt.callLater(editor.openPortMenu,modelData.ref,editor.objectMenuPosition)
            }
            onObjectAdded: (index,item) => objectMenu.insertItem(index+2,item)
            onObjectRemoved: (index,item) => objectMenu.removeItem(item)
        }
        LaneMapMenuItem {
            objectName: "circuit-context-bypass"
            visible: !!editor.instance && !editor.instance.sum
            text: editor.instance?.bypass ? qsTr("Rétablir") : qsTr("Contourner")
            onTriggered: editor.toggleBypass()
        }
        LaneMapMenuItem {
            objectName: "circuit-context-move"
            visible: !!editor.instance && !editor.instance.sum && !!editor.insertionRef &&
                editor.insertionRef.objectId !== editor.selectedId
            text: qsTr("Déplacer après le port sélectionné")
            onTriggered: editor.moveSelected()
        }
        LaneMapMenuItem {
            objectName: "circuit-context-remove"
            visible: !!editor.instance && !editor.instance.sum
            text: qsTr("Retirer le composant")
            danger: true
            onTriggered: editor.removeSelected()
        }
        LaneMapMenuItem {
            visible: !!editor.definition?.composition
            text: qsTr("Ouvrir la composition…")
            onTriggered: Qt.callLater(composer.begin,editor.definition.composition)
        }
        LaneMapMenuItem {
            objectName: "circuit-context-remove-bus"
            visible: editor.removableBus
            text: qsTr("Retirer le bus vide")
            danger: true
            onTriggered: editor.removeBus()
        }
        LaneMapMenuItem {
            text: editor.routingSelected ? qsTr("Voir le routage") : qsTr("Voir l’inspecteur")
            onTriggered: editor.pick(editor.selectedId,null)
        }
    }
    function editCut(remove) {
        const hz = number(cutHz.text)
        if (!Number.isFinite(hz)) { error = qsTr("Fréquence numérique requise."); return }
        command("edit", {cut:{hz,remove}})
    }
    function number(text) { return text.trim() ? Number(text.replace(",", ".")) : NaN }
    function editValue(key, text) {
        const value = number(text)
        if (!Number.isFinite(value)) { error = qsTr("Valeur numérique requise."); return }
        editParameter(key, value)
    }
    function editParameter(key, value) {
        const values = {}; values[key] = value
        command("edit", {values})
    }
    Styled.Dialog {
        id: busDialog
        title: qsTr("Créer un bus non raccordé")
        anchors.centerIn: Overlay.overlay
        modal: true
        standardButtons: Dialog.Ok | Dialog.Cancel
        contentItem: ColumnLayout {
            Styled.TextField { id: busName; placeholderText: qsTr("Nom"); Layout.fillWidth: true }
            ValueField { id: busWidth; placeholderText: qsTr("Nombre de canaux"); Layout.fillWidth: true }
        }
        onAccepted: {
            const width=editor.number(busWidth.text)
            if (!Number.isInteger(width)) { editor.error=qsTr("Largeur entière requise."); return }
            editor.command("routing",{type:"createBus",name:busName.text,width,destinations:[]})
        }
    }
    Styled.Dialog {
        id: effectLibrary
        objectName: "object-effect-dialog"
        title: qsTr("Bibliothèque de composants")
        anchors.centerIn: Overlay.overlay
        modal: true
        width: Math.min((Overlay.overlay?.width ?? Theme.dialogWidth) - Theme.space4, Theme.dialogWidth * 2)
        height: Math.min((Overlay.overlay?.height ?? Theme.dialogWidth) - Theme.space4, Theme.dialogWidth * 2)
        property var detail: null
        property var descriptor: null
        property string catalogError: ""
        property bool loading: false
        property int requested: 0
        onOpened: { detail = null; descriptor = null; catalogError = ""; availableEffects.selectedKey = "" }
        onClosed: { ++requested; loading = false }
        function choose(entry) {
            const request = ++requested
            detail = entry
            descriptor = null
            catalogError = ""
            loading = false
            if (!entry.selection) return
            if (entry.value?.engine !== "faust") {
                descriptor = entry.value
                return
            }
            loading = true
            editor.resources.readComponentDefinition(entry.selection,effectLibrary,(data,message)=>{
                if (request !== requested) return
                loading = false
                if (message || data?.id !== entry.selection) {
                    catalogError = message || qsTr("Définition absente ou incohérente.")
                    return
                }
                descriptor = data
            })
        }
        contentItem: ColumnLayout {
            SplitView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                ObjectTree {
                    id: availableEffects
                    objectName: "component-library-tree"
                    SplitView.preferredWidth: Theme.dictionaryContextWidth
                    SplitView.minimumWidth: Theme.laneMapPortalWidth
                    nodes: editor.effects
                    onPicked: entry => effectLibrary.choose(entry)
                }
                ColumnLayout {
                    SplitView.fillWidth: true
                    Label {
                        Layout.fillWidth: true
                        text: effectLibrary.catalogError || (effectLibrary.loading ? qsTr("Lecture de la définition…")
                            : effectLibrary.descriptor ? effectLibrary.detail.label : qsTr("Choisissez une définition."))
                        wrapMode: Text.Wrap
                        color: effectLibrary.catalogError ? Theme.warn : Theme.textStrong
                    }
                    ObjectTree {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        openRoot: true
                        nodes: effectLibrary.descriptor ? [Objects.fieldNode(
                            effectLibrary.descriptor.nature ? "ComponentDefinition" : qsTr("Fiche DSP"),
                            effectLibrary.descriptor,["definition"])] : []
                    }
                }
            }
            ActionButton {
                text: qsTr("Choisir ce composant")
                objectName: "choose-component-definition"
                variant: "primary"
                Layout.fillWidth: true
                enabled: !!effectLibrary.detail?.selection && !!effectLibrary.descriptor && !effectLibrary.loading
                onClicked: {
                    editor.effectSelection = effectLibrary.detail.selection
                    editor.effectName = effectLibrary.detail.label
                    effectLibrary.close()
                }
            }
        }
    }
    function editRoute(index, destination, level, mute, channelMap) {
        const levelDb=number(level)
        if (!Number.isFinite(levelDb)) { error=qsTr("Niveau numérique requis."); return }
        if (!channelMap?.length) { error=qsTr("Affectation des canaux requise."); return }
        const route={destination,levelDb,mute,channelMap}
        const rows=routeRows.slice()
        if (index >= 0) rows[index]=route
        else rows.push(route)
        command("routing",{type:"destinations",objectId:selectedId,destinations:rows})
    }
    Component.onCompleted: read()
    Connections {
        target: editor.client
        function onEventReceived(type, data) {
            if (type !== "models.changed" || data?.id !== editor.modelId) return
            const revision = Number(data.revision)
            if (revision <= editor.eventSeen) return
            editor.eventSeen = revision
            if (data.removed) {
                editor.stale = true
                editor.insertionOpen = false
                insertionMenu.close()
                objectMenu.close()
                effectLibrary.close()
                editor.error = qsTr("Circuit supprimé.")
            } else if (data.circuit) {
                editor.applyDocument(data.circuit)
            }
            if (editor.awaitingEvent >= 0 && revision >= editor.awaitingEvent) {
                eventDeadline.stop()
                editor.awaitingEvent = -1
                editor.pending = false
            }
        }
        function onConnectedChanged() {
            if (!editor.client.connected) {
                eventDeadline.stop()
                editor.awaitingEvent = -1
                editor.pending = false
                editor.eventSeen = -1
                editor.stale = true
                editor.insertionOpen = false
                insertionMenu.close()
                objectMenu.close()
                effectLibrary.close()
                editor.error = qsTr("Connexion perdue. Relire le circuit après reconnexion.")
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Theme.space2
        spacing: Theme.space2
        RowLayout {
            Layout.fillWidth: true
            Label {
                Layout.fillWidth: true
                text: editor.circuit ? editor.circuit.name + " · " + editor.circuit.buildTarget.format : qsTr("Circuit")
                color: Theme.textStrong
                font.pixelSize: Theme.fontTitle
            }
            Label {
                text: editor.pending ? qsTr("Opération en cours…") : editor.circuit?.revision.slice(0,12) || ""
                font.family: Theme.fontMono
                color: Theme.textSecondary
            }
            ActionButton {
                objectName: "circuit-toggle-model"
                text: editor.showModel ? qsTr("Masquer le modèle objet") : qsTr("Modèle objet")
                onClicked: editor.showModel = !editor.showModel
            }
            ActionButton {
                text: qsTr("Nouveau bus…")
                enabled: editor.ready
                onClicked: busDialog.open()
            }
            ActionButton {
                text: qsTr("Composer…")
                enabled: editor.ready
                onClicked: composer.begin(null)
            }
            ActionButton {
                text: qsTr("Relire")
                enabled: !editor.pending && editor.client?.connected
                onClicked: editor.read()
            }
        }
        Label {
            Layout.fillWidth: true
            visible: !!editor.error
            text: editor.error
            color: Theme.warn
            wrapMode: Text.Wrap
        }
        Label {
            Layout.fillWidth: true
            visible: !!editor.publication
            text: qsTr("Définition publiée : ") + editor.publication
            color: Theme.textSecondary
            elide: Text.ElideRight
        }
        SplitView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Rectangle {
                objectName: "circuit-model-panel"
                visible: editor.showModel
                SplitView.preferredWidth: Theme.dictionaryContextWidth
                SplitView.minimumWidth: Theme.laneMapPortalWidth
                color: Theme.bgPanel
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Theme.space2
                    Label { text: qsTr("Modèle objet"); color: Theme.textStrong; font.weight: Font.DemiBold }
                    ObjectTree {
                        id: tree
                        objectName: "circuit-object-tree"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        nodes: editor.hierarchy
                        openRoot: true
                        onPicked: entry => editor.pick(entry.objectId, entry.value)
                    }
                }
            }
            Rectangle {
                SplitView.fillWidth: true
                SplitView.minimumWidth: Theme.dictionaryContextWidth
                color: Theme.bgCanvas
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Theme.space3
                    CircuitGraph {
                        id: circuitGraph
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        circuit: editor.circuit
                        selectedId: editor.selectedId
                        selectedAnchor: editor.insertionRef
                        editable: editor.ready
                        onPicked: id => editor.pick(id, null)
                        onInsertionRequested: (ref, position) => editor.openPortMenu(ref,circuitGraph.mapToItem(editor,position.x,position.y))
                        onContextRequested: (id, position) => editor.openObjectMenu(id,circuitGraph.mapToItem(editor,position.x,position.y))
                    }
                    ColumnLayout {
                        objectName: "circuit-insertion-form"
                        Layout.fillWidth: true
                        visible: editor.insertionOpen
                        RowLayout {
                            Layout.fillWidth: true
                            Label {
                                Layout.fillWidth: true
                                text: qsTr("%1 · après %2").arg(editor.insertionKinds[editor.insertionKind]).arg(editor.insertionRef ? Objects.endpoint(editor.circuit,editor.insertionRef).label : "")
                                color: Theme.textStrong
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            ActionButton { text: qsTr("Fermer"); onClicked: editor.insertionOpen = false }
                        }
                        ActionButton {
                            objectName: "object-effect-library"
                            Layout.fillWidth: true
                            visible: editor.insertionKind === 0
                            text: editor.effectName || qsTr("Choisir dans la bibliothèque…")
                            onClicked: effectLibrary.open()
                        }
                        Styled.TextField {
                            id: cuts
                            objectName: "circuit-insertion-cuts"
                            Layout.fillWidth: true
                            visible: editor.insertionKind === 1
                            placeholderText: qsTr("Fréquences de coupure (Hz), séparées par ;")
                        }
                        ValueField {
                            id: copies
                            Layout.fillWidth: true
                            visible: editor.insertionKind === 3
                            placeholderText: qsTr("Nombre de branches")
                        }
                        Styled.ComboBox {
                            id: dry
                            Layout.fillWidth: true
                            visible: editor.insertionKind === 2
                            model: editor.dryPorts
                            textRole: "label"
                            currentIndex: -1
                            displayText: currentIndex < 0 ? qsTr("Choisir le port Dry") : currentText
                        }
                        ValueField {
                            id: wet
                            Layout.fillWidth: true
                            visible: editor.insertionKind === 2
                            placeholderText: qsTr("Wet")
                            unit: "%"
                        }
                        ActionButton {
                            objectName: "object-insert"
                            Layout.fillWidth: true
                            text: qsTr("Insérer")
                            variant: "primary"
                            enabled: editor.ready && !!editor.insertionRef &&
                                (editor.insertionKind === 0 ? !!editor.effectSelection :
                                 editor.insertionKind === 1 ? !!cuts.text.trim() : editor.insertionKind === 3 ? !!copies.text.trim() : dry.currentIndex >= 0 && !!wet.text.trim())
                            onClicked: {
                                const after = editor.insertionRef
                                if (editor.insertionKind === 0)
                                    editor.command("insert", {type:"effect", after, selection:editor.effectSelection})
                                else if (editor.insertionKind === 1) {
                                    const frequencies = cuts.text.split(";").map(t => editor.number(t))
                                    if (frequencies.some(x => !Number.isFinite(x))) { editor.error = qsTr("Fréquences numériques requises."); return }
                                    editor.command("insert", {type:"splitter", after, mode:"bands", bands:frequencies.length+1, cuts:frequencies})
                                } else if (editor.insertionKind === 3) {
                                    const bands = editor.number(copies.text)
                                    if (!Number.isInteger(bands)) { editor.error = qsTr("Nombre entier de branches requis."); return }
                                    editor.command("insert", {type:"splitter",after,mode:"copy",bands})
                                } else {
                                    const wetPct = editor.number(wet.text)
                                    if (!Number.isFinite(wetPct)) { editor.error = qsTr("Valeur numérique requise."); return }
                                    editor.command("insert", {type:"wetDry", after, dry:editor.dryPorts[dry.currentIndex].ref, wetPct})
                                }
                            }
                        }
                    }
                }
            }
            Rectangle {
                SplitView.preferredWidth: Theme.dictionaryContextWidth
                SplitView.minimumWidth: Theme.laneMapPortalWidth
                color: Theme.bgPanel
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Theme.space2
                    Label {
                        text: editor.selected ? Objects.name(editor.circuit, editor.selected) : qsTr("Inspecteur du contrat")
                        color: Theme.textStrong
                        font.weight: Font.DemiBold
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                    }
                    RowLayout {
                        visible: !!editor.instance && !editor.instance?.sum
                        ActionButton {
                            text: editor.instance?.bypass ? qsTr("Rétablir") : qsTr("Contourner")
                            enabled: editor.ready && !!editor.instance
                            onClicked: editor.toggleBypass()
                        }
                        ActionButton {
                            text: qsTr("Retirer")
                            variant: "danger"
                            enabled: editor.ready && !!editor.instance
                            onClicked: editor.removeSelected()
                        }
                    }
                    ActionButton {
                        Layout.fillWidth: true
                        visible: !!editor.definition?.composition
                        text: qsTr("Ouvrir la composition…")
                        enabled: editor.ready
                        onClicked: composer.begin(editor.definition.composition)
                    }
                    ActionButton {
                        Layout.fillWidth: true
                        visible: !!editor.instance && !editor.instance?.sum
                        text: qsTr("Déplacer après le port sélectionné")
                        enabled: editor.ready && !!editor.insertionRef
                        onClicked: editor.moveSelected()
                    }
                    ActionButton {
                        visible: editor.removableBus
                        text: qsTr("Retirer le bus vide")
                        enabled: editor.ready
                        variant: "danger"
                        onClicked: editor.removeBus()
                    }
                    ScrollView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        ColumnLayout {
                            width: parent.width
                            ColumnLayout {
                                visible: editor.routingSelected
                                Layout.fillWidth: true
                                Label { text: qsTr("Envois du routage"); color: Theme.textStrong }
                                Repeater {
                                    model: editor.routeRows
                                    delegate: ColumnLayout {
                                        required property var modelData
                                        required property int index
                                        Layout.fillWidth: true
                                        Label {
                                            text: Objects.endpoint(editor.circuit,modelData.destination).label
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                            color: Theme.textStrong
                                        }
                                        RowLayout {
                                            Layout.fillWidth: true
                                            ValueField { id: level; text: String(modelData.levelDb); unit:"dB"; Layout.fillWidth: true }
                                            Styled.CheckBox { id: muted; text: qsTr("Muet"); checked: modelData.mute }
                                        }
                                        LaneChannelField {
                                            id: channelMap
                                            Layout.fillWidth: true
                                            sourceWidth: editor.selected?.ports[0]?.channels || 0
                                            targetWidth: Objects.endpoint(editor.circuit,modelData.destination).port?.channels || 0
                                            targetName: Objects.endpoint(editor.circuit,modelData.destination).label
                                            text: Presentation.formatPairs(modelData.channelMap)
                                        }
                                        Label {
                                            Layout.fillWidth: true
                                            text: channelMap.hint
                                            color: channelMap.pairs ? Theme.textSecondary : Theme.warn
                                            wrapMode: Text.Wrap
                                        }
                                        RowLayout {
                                            ActionButton {
                                                text: qsTr("Appliquer")
                                                enabled: editor.ready && !!channelMap.pairs
                                                onClicked: editor.editRoute(index,modelData.destination,level.text,muted.checked,channelMap.pairs)
                                            }
                                            ActionButton {
                                                text: qsTr("Déconnecter")
                                                enabled: editor.ready
                                                onClicked: editor.command("routing",{type:"destinations",objectId:editor.selectedId,
                                                    destinations:editor.routeRows.filter((r,i)=>i!==index)})
                                            }
                                        }
                                    }
                                }
                                Styled.ComboBox {
                                    id: routeTarget
                                    Layout.fillWidth: true
                                    model: editor.routeTargets
                                    textRole: "label"
                                    currentIndex: -1
                                    displayText: currentIndex<0 ? qsTr("Destination") : currentText
                                    onActivated: routeMap.clear()
                                }
                                ValueField {
                                    id: routeLevel
                                    Layout.fillWidth: true
                                    placeholderText: qsTr("Niveau d’envoi")
                                    unit: "dB"
                                }
                                LaneChannelField {
                                    id: routeMap
                                    Layout.fillWidth: true
                                    sourceWidth: editor.selected?.ports[0]?.channels || 0
                                    targetWidth: editor.routeTargets[routeTarget.currentIndex]?.width || 0
                                    targetName: editor.routeTargets[routeTarget.currentIndex]?.label || ""
                                }
                                Label {
                                    Layout.fillWidth: true
                                    color: routeMap.pairs ? Theme.textSecondary : Theme.warn
                                    text: routeMap.hint
                                    wrapMode: Text.Wrap
                                }
                                Styled.CheckBox { id: routeMute; text: qsTr("Muet") }
                                ActionButton {
                                    text: qsTr("Connecter")
                                    enabled: editor.ready && routeTarget.currentIndex>=0 && !!routeLevel.text.trim() && !!routeMap.pairs
                                    onClicked: editor.editRoute(-1,editor.routeTargets[routeTarget.currentIndex].ref,routeLevel.text,routeMute.checked,routeMap.pairs)
                                }
                            }
                            RowLayout {
                                visible: editor.instance?.splitter?.mode === "bands"
                                Layout.fillWidth: true
                                ValueField {
                                    id: cutHz
                                    Layout.fillWidth: true
                                    placeholderText: qsTr("Coupure")
                                    unit: "Hz"
                                }
                                ActionButton {
                                    text: "+"
                                    enabled: editor.ready && !!cutHz.text
                                    onClicked: editor.editCut(false)
                                }
                                ActionButton {
                                    text: "−"
                                    enabled: editor.ready && !!cutHz.text
                                    onClicked: editor.editCut(true)
                                }
                            }
                            ParameterLinks {
                                Layout.fillWidth: true
                                visible: editor.circuit?.buildTarget.format === "vst3" && ["faust","processing"].includes(editor.definition?.implementation.kind)
                                enabled: editor.ready
                                lanes: editor.linkLanes
                                target: editor.linkLanes[0]?.steps.find(s=>s.id===editor.selectedId)
                                onEdited: links => editor.command("edit", {parameterBindings:Objects.publicBindings(editor.selectedId,links)})
                            }
                            NativeModulationEditor {
                                Layout.fillWidth: true
                                visible: editor.definition?.implementation.kind === "faust"
                                enabled: editor.ready
                                effect: editor.parameters?.source?.lp?.scDsp?.[editor.instance?.definition.id]
                                ownerKey: editor.modelId + "/" + (editor.instance?.id || "")
                                modulations: editor.instance?.modulations || []
                                allowEnvelope: editor.circuit?.buildTarget.format === "vst3"
                                dspLibrary: editor.dspLibrary
                                onEdited: values => editor.command("edit", {modulation:values.length ? values : null})
                            }
                            Label {
                                visible: (editor.circuit?.publicInterface?.availableParameters || []).some(p=>p.instanceId===editor.selectedId)
                                text: qsTr("Paramètres disponibles pour l’atelier graphique")
                                color: Theme.textPrimary
                            }
                            Repeater {
                                model: (editor.circuit?.publicInterface?.availableParameters || []).filter(p=>p.instanceId===editor.selectedId)
                                delegate: Label {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    text: modelData.label + (modelData.type === "number"
                                        ? " · " + modelData.min + " – " + modelData.max + " " + (modelData.unit || "")
                                        : "")
                                    color: Theme.textSecondary
                                    wrapMode: Text.Wrap
                                }
                            }
                            DspSheetButton {
                                id: inspectorSheet
                                visible: available
                                descriptors: editor.sheetDescriptor || ({})
                                dspLibrary: editor.dspLibrary
                                stage: editor.instance?.wetDry ? "mx_laneSum_{width}" : editor.docStep?.stage || ""
                                dspTarget: ({scope: editor.instance?.wetDry ? "synthdef" : editor.docStep?.scope || "", targetId:""})
                                appliedVariant: editor.docStep?.variant || null
                                value: editor.instance?.parameterValues || ({})
                                context: ({width: editor.instance?.ports.find(p=>p.role==="main")?.channels,
                                    targetLabel:editor.definition?.name || ""})
                                onClicked: openDetached()
                            }
                            Repeater {
                                model: editor.definition?.parameters.filter(p =>
                                    p.role !== "transport" && ["number","boolean"].includes(typeof editor.instance?.parameterValues[p.id]) &&
                                    (editor.definition.implementation.kind === "faust" || !!editor.instance?.wetDry || editor.definition.implementation.kind === "processing")) || []
                                delegate: RowLayout {
                                    id: parameterRow
                                    required property var modelData
                                    readonly property bool booleanParameter: typeof editor.instance?.parameterValues[modelData.id] === "boolean"
                                    Layout.fillWidth: true
                                    Label {
                                        Layout.fillWidth: true
                                        text: modelData.label || modelData.id
                                        color: inspectorSheet.highlightedKeys.includes(modelData.id) ? Theme.accent : Theme.textPrimary
                                    }
                                    ToggleSwitch {
                                        objectName: "object-parameter-toggle-" + modelData.id
                                        visible: parameterRow.booleanParameter
                                        enabled: editor.ready
                                        checked: editor.instance?.parameterValues[modelData.id] === true
                                        Accessible.name: modelData.label || modelData.id
                                        emphasized: inspectorSheet.highlightedKeys.includes(modelData.id)
                                        onToggled: checked => editor.editParameter(modelData.id, checked)
                                        HoverHandler { onHoveredChanged: inspectorSheet.highlightControl(modelData.id, hovered) }
                                    }
                                    ValueField {
                                        id: value
                                        visible: !parameterRow.booleanParameter
                                        Layout.preferredWidth: Theme.laneMapPillWidth
                                        unit: modelData.unit || ""
                                        text: String(editor.instance?.parameterValues[modelData.id] ?? "")
                                        enabled: editor.ready
                                        onAccepted: editor.editValue(modelData.id, text)
                                        HoverHandler { onHoveredChanged: inspectorSheet.highlightControl(modelData.id, hovered) }
                                    }
                                    ActionButton {
                                        visible: !parameterRow.booleanParameter
                                        text: qsTr("Appliquer")
                                        enabled: editor.ready
                                        onClicked: editor.editValue(modelData.id, value.text)
                                    }
                                }
                            }
                            Label {
                                Layout.fillWidth: true
                                text: JSON.stringify(editor.detail ?? editor.selected ?? editor.circuit?.publicInterface ?? {}, null, 2)
                                textFormat: Text.PlainText
                                wrapMode: Text.WrapAnywhere
                                font.family: Theme.fontMono
                                font.pixelSize: Theme.fontMonoNormal
                                color: Theme.textSecondary
                            }
                        }
                    }
                }
            }
        }
    }
}
