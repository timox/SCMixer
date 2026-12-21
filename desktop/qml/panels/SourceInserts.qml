import "../dsp"
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import QtQuick.Layouts
import QtQuick.Shapes
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"
import "../controls/EngineStatus.js" as EngineStatus

ColumnLayout {
    id: panel

    required property var resource
    required property var client
    required property var source
    required property string engineStatus
    readonly property bool running: engineStatus === "running"
    property var dspLibrary: null
    property var dspEnvelope: null
    property var returnEnvelope: null
    property var graph: []
    property string focusInstance: ""
    property string selectedPath: ""
    // Premier canal de la source envoyé à l'effet quand il est plus étroit que la source.
    readonly property int signalWidth: source?.routedWidth ?? source?.width ?? 2
    property int firstChannel: 0
    readonly property string channelMap: JSON.stringify([sourceId, signalWidth, source?.inputs])
    onChannelMapChanged: firstChannel = 0
    readonly property int effectWidth: selectedEffect?.layout?.inputs?.[0] ?? 0
    readonly property var channelChoices: {
        const width = panel.signalWidth
        const n = effectWidth
        if (!n || n >= width) return []
        const list = []
        if (n === 2 && source?.inputs?.length && source.inputs.every(p => p.width === 2))
            return source.inputs.map((p,i) => ({first:2*i+1, label:qsTr("Entrées %1–%2").arg(p.first).arg(p.first+1)}))
        for (let first = 1; first - 1 + n <= width; ++first)
            list.push({first, label: n === 1 ? qsTr("Canal %1").arg(first) : qsTr("Canaux %1 à %2").arg(first).arg(first + n - 1)})
        return list
    }
    property bool browsed: false
    property int revision: 0
    property var pending: ({})
    property string errorText: ""
    readonly property string sourceId: source?.id || ""
    readonly property var inserts: source?.inserts || []
    readonly property var catalog: resource?.catalog?.document || {}
    readonly property var selectedEffect: (catalog.effects || []).find(e => e.path === selectedPath)
    // Bibliothèque proposée sur place : effets prêts du catalogue, ceux d'une autre largeur signalés.
    readonly property var libraryChoices: (catalog.effects || []).filter(e => !e.status || e.status === "ready").map(e => ({
        path: e.path,
        label: e.name + (e.vendor ? " · " + e.vendor : "") + (e.layout && e.layout.inputs?.[0] !== (panel.signalWidth) ? qsTr(" — %1 canaux").arg(e.layout.inputs?.[0] ?? 0) : "")
    }))
    property string chosenBefore: ""
    readonly property var positions: graph.filter(stage => stage.beforeStep)
    readonly property var selectedPosition: positions.find(stage => stage.beforeStep === chosenBefore)
    readonly property string beforeStage: selectedPosition?.stage || resource?.beforeStage || ""
    readonly property int stageIndex: graph.findIndex(s => s.stage === beforeStage)
    readonly property string nextLabel: graph[stageIndex]?.label || beforeStage
    readonly property string previousLabel: stageIndex > 0 ? graph[stageIndex - 1].label : ""
    readonly property bool connected: client?.connected === true
    readonly property string mimeType: "application/x-scmixer-vst3-path"
    readonly property string insertionProblem: {
        if (!connected) return qsTr("Connexion au moteur interrompue.")
        if (!running) return EngineStatus.insertionUnavailable(engineStatus)
        if (!sourceId) return qsTr("Ajoutez une source pour y insérer un effet.")
        if (resource?.loading || resource?.document?.available === undefined) return qsTr("Vérification de l’hôte VST3…")
        if (resource.document.available !== true) return qsTr("Hôte VST3 indisponible.")
        if (pending.add) return qsTr("Insertion en cours…")
        return ""
    }
    readonly property string choiceProblem: problemFor(selectedPath, browsed)
    spacing: Theme.space5

    function pathKey(path) { return path.replace(/\\/g, "/").toLowerCase() }
    function problemFor(path, fromBrowser) {
        if (insertionProblem) return insertionProblem
        if (!path) return qsTr("Choisissez un effet dans le catalogue, ou glissez-le ici.")
        if (fromBrowser && !/\.vst3$/i.test(path)) return qsTr("Choisissez le fichier ou le dossier d’un module .vst3.")
        if ((catalog.blacklist || []).some(entry => pathKey(entry) === pathKey(path))) return qsTr("Cet effet figure dans la liste noire.")
        const incident = (catalog.issues || []).find(entry => entry.path && pathKey(entry.path) === pathKey(path))
        if (incident) return incident.message || qsTr("Incident à l’analyse de cet effet.")
        const effect = (catalog.effects || []).find(e => e.path === path)
        if (effect && effect.status && effect.status !== "ready") return qsTr("Cet effet n’est pas prêt.")
        const width = panel.signalWidth
        const n = effect?.layout?.inputs?.[0]
        if (n !== undefined && (n !== effect.layout.outputs?.[0] || n < 1))
            return qsTr("Effet à %1 entrées et %2 sorties : entrées et sorties doivent avoir la même largeur.").arg(n).arg(effect.layout.outputs?.[0] ?? 0)
        if (n !== undefined && n > width)
            return qsTr("Effet à %1 canaux : cette source n’en a que %2.").arg(n).arg(width)
        if (n === 2 && width > 2 && !firstChannel) return qsTr("Choisissez une paire ou séparez les entrées.")
        if (n !== undefined && firstChannel - 1 + n > width)
            return qsTr("Canaux %1 à %2 hors de la source (%3 canaux).").arg(firstChannel).arg(firstChannel - 1 + n).arg(width)
        if (!effect && !fromBrowser) return qsTr("Cet effet ne figure plus dans le catalogue.")
        return ""
    }
    function chooseEffect(path, fromBrowser = false) {
        selectedPath = path || ""
        firstChannel = 0
        browsed = fromBrowser
        errorText = ""
    }
    function insertEffect(path) {
        if (path !== selectedPath) chooseEffect(path)
        if (problemFor(path, browsed)) return false
        if (firstChannel >= 1) resource.insertOnChannels(sourceId, path, selectedPosition?.beforeStep ?? "", firstChannel, panel, begin("add"))
        else if (selectedPosition) resource.addBefore(sourceId,path,selectedPosition.beforeStep,panel,begin("add"))
        else resource.add(sourceId,path,panel,begin("add"))
        return true
    }
    function open(instanceId) { focusInstance = instanceId || "" }
    function refreshAvailability() {
        if (visible && running && connected && !resource?.loading) resource?.refresh()
    }
    function begin(key) {
        const serial = revision
        pending = Object.assign({}, pending, {[key]: true})
        errorText = ""
        return (ok, message) => {
            if (serial !== revision) return
            const next = Object.assign({}, pending)
            delete next[key]
            pending = next
            if (!ok) errorText = message
        }
    }
    function invalidateRequests() { ++revision; pending = ({}); errorText = "" }
    onSourceIdChanged: { invalidateRequests(); focusInstance = ""; chosenBefore = "" }
    onRunningChanged: {
        if (!running) invalidateRequests()
        else Qt.callLater(refreshAvailability)
    }
    onConnectedChanged: if (!connected) invalidateRequests()
    onVisibleChanged: if (visible) Qt.callLater(refreshAvailability)
    Component.onCompleted: Qt.callLater(refreshAvailability)

    component Caption: Label {
        color: Theme.textStrong
        font.pixelSize: Theme.fontSmall
        font.weight: Font.DemiBold
    }
    component StageChip: Label {
        padding: Theme.graphControlGap
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        color: Theme.textPrimary
        font.pixelSize: Theme.fontSmall
        background: Rectangle { radius: Theme.radiusControl; color: Theme.bgRaised }
        HoverHandler { id: chipHover }
        Styled.ToolTip.visible: truncated && chipHover.hovered
        Styled.ToolTip.text: text
    }
    component SheetLink: ToolButton {
        contentItem: Label { text: parent.text; color: Theme.accent; font.pixelSize: Theme.fontSmall }
        background: Rectangle { color: "transparent"; border.color: parent.visualFocus ? Theme.focusRing : "transparent" }
    }
    Label {
        Layout.fillWidth: true
        readonly property bool waiting: panel.engineStatus === "waitingTimox" && !panel.errorText && !panel.resource?.error
        padding: waiting ? Theme.space5 : 0
        text: panel.errorText || panel.resource?.error || panel.insertionProblem
        textFormat: Text.PlainText
        color: panel.errorText || panel.resource?.error ? Theme.stateDangerText : Theme.warn
        font.pixelSize: Theme.fontSmall
        visible: !!text
        wrapMode: Text.Wrap
        background: Rectangle { color: parent.waiting ? Theme.cautionBg : "transparent"; radius: Theme.radiusControl }
    }
    Pane {
        Layout.fillWidth: true
        padding: Theme.graphSectionGap
        visible: !!panel.sourceId
        background: Rectangle { radius: Theme.radiusCard; color: Theme.bgPanel }
        contentItem: ColumnLayout {
            Caption { text: qsTr("Position dans la chaîne") }
            Styled.ComboBox {
                Layout.fillWidth: true
                visible: panel.positions.length > 1
                objectName: "vst-insertion-position"
                Accessible.name: qsTr("Insérer avant le traitement")
                model: panel.positions
                textRole: "label"
                currentIndex: panel.positions.findIndex(stage => stage.stage === panel.beforeStage)
                onActivated: index => panel.chosenBefore = panel.positions[index].beforeStep
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.graphControlGap
                StageChip {
                    objectName: "vst-previous-stage"
                    visible: !!panel.previousLabel
                    Layout.maximumWidth: panel.width * 0.38
                    text: panel.previousLabel
                }
                Rectangle { visible: !!panel.previousLabel; implicitWidth: Theme.graphSectionGap; implicitHeight: Theme.graphFrameStroke; color: Theme.textSecondary }
                StageChip {
                    text: qsTr("Inserts VST3 · %1").arg(panel.inserts.length)
                    color: Theme.catPlugin; font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoSmall
                    background: Rectangle { radius: Theme.radiusTag; color: Theme.catPluginBg; border.color: Theme.catPluginLine }
                }
                Rectangle { visible: !!panel.nextLabel; implicitWidth: Theme.graphSectionGap; implicitHeight: Theme.graphFrameStroke; color: Theme.textSecondary }
                StageChip { text: panel.nextLabel; visible: !!text; Layout.fillWidth: true; Layout.maximumWidth: implicitWidth; Layout.minimumWidth: 0 }
                Item { Layout.fillWidth: true }
            }
            Label {
                Layout.fillWidth: true
                visible: !!panel.nextLabel
                text: qsTr("Le prochain insert sera placé avant %1.").arg(panel.nextLabel)
                color: Theme.textSecondary
                font.pixelSize: Theme.fontSmall
                wrapMode: Text.Wrap
            }
            Flow {
                Layout.fillWidth: true
                Layout.preferredHeight: childrenRect.height
                spacing: Theme.graphControlGap
                visible: insertSheet.available || returnSheet.available
                SheetLink {
                    visible: returnSheet.available
                    text: qsTr("Retour vers %1 · fiche DSP").arg(panel.nextLabel)
                    onClicked: returnSheet.openDspSheet(false)
                }
                SheetLink {
                    visible: insertSheet.available
                    text: qsTr("Insert · fiche DSP")
                    onClicked: insertSheet.openDspSheet(false)
                }
            }
        }
    }
    DspSheetButton {
        id: returnSheet
        visible: false
        dspLibrary: panel.dspLibrary
        descriptors: panel.returnEnvelope || ({})
        context: ({width: panel.signalWidth, targetLabel: panel.source?.name})
        dspTarget: ({scope: "insert", targetId: panel.sourceId})
        stage: "inserts/return"
    }
    DspSheetButton {
        id: insertSheet
        visible: false
        dspLibrary: panel.dspLibrary
        descriptors: panel.dspEnvelope || ({})
        context: ({width: panel.signalWidth, targetLabel: panel.source?.name})
        dspTarget: ({scope: "insert", targetId: panel.sourceId})
        stage: "inserts"
    }
    Repeater {
        model: panel.inserts
        delegate: ColumnLayout {
            id: row
            required property int index
            required property var modelData
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            VstInsertCard {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                instance: row.modelData
                position: row.index + 1
                connected: panel.connected
                pending: !!panel.pending[instanceId]
                controlsOpen: panel.focusInstance === instanceId
                onShowControls: panel.open(controlsOpen ? "" : instanceId)
                onRemove: panel.resource.remove(panel.sourceId, instanceId, panel, panel.begin(instanceId))
                canReplace: !panel.choiceProblem
                onReplace: panel.resource.replace(panel.sourceId,instanceId,panel.selectedPath,panel,panel.begin(instanceId))
            }
        }
    }
    VstControls {
        Layout.fillWidth: true
        resource: panel.resource
        sourceId: panel.sourceId
        instance: panel.inserts.find(item => item.instanceId === panel.focusInstance) || null
        visible: panel.running && instance?.status === "active"
    }
    Pane {
        id: addition
        implicitWidth: 0
        implicitHeight: contentItem.implicitHeight + topPadding + bottomPadding
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        padding: Theme.space5
        background: Shape {
            implicitWidth: 0
            implicitHeight: 0
            ShapePath {
                strokeColor: dropZone.containsDrag ? Theme.accent : Theme.actionBorder
                strokeWidth: Theme.graphFrameStroke
                strokeStyle: ShapePath.DashLine
                fillColor: dropZone.containsDrag ? Theme.selectionZone3 : "transparent"
                PathRectangle {
                    x: Theme.graphFrameStroke
                    y: Theme.graphFrameStroke
                    width: Math.max(0, addition.width - 2 * x)
                    height: Math.max(0, addition.height - 2 * y)
                    radius: Theme.radiusCard
                }
            }
            DropArea {
                id: dropZone
                objectName: "vst-insert-drop"
                anchors.fill: parent
                keys: [panel.mimeType]
                onDropped: drop => {
                    const path = drop.getDataAsString(panel.mimeType) || drop.source?.pluginPath || ""
                    if (path) { panel.chooseEffect(path); drop.acceptProposedAction() }
                }
            }
        }
        contentItem: ColumnLayout {
            spacing: Theme.graphSectionGap
            Caption { text: qsTr("Ajouter un insert") }
            Styled.ComboBox {
                objectName: "vst-insert-library"
                Layout.fillWidth: true
                model: panel.libraryChoices
                textRole: "label"
                valueRole: "path"
                currentIndex: panel.libraryChoices.findIndex(c => c.path === panel.selectedPath)
                displayText: currentIndex < 0 ? qsTr("Choisir dans la bibliothèque (%1 effets)…").arg(panel.libraryChoices.length) : currentText
                enabled: panel.libraryChoices.length > 0
                Accessible.name: qsTr("Effet VST3 du catalogue")
                onActivated: index => panel.chooseEffect(panel.libraryChoices[index].path)
            }
            RowLayout {
                visible: panel.channelChoices.length > 0
                Layout.fillWidth: true
                Label {
                    text: qsTr("Canaux de la source traités")
                    color: Theme.textSecondary
                    font.pixelSize: Theme.fontSmall
                }
                Styled.ComboBox {
                    objectName: "vst-insert-channels"
                    Layout.fillWidth: true
                    model: panel.channelChoices
                    textRole: "label"
                    currentIndex: panel.channelChoices.findIndex(c => c.first === panel.firstChannel)
                    Accessible.name: qsTr("Canaux de la source envoyés à l’effet")
                    onActivated: index => panel.firstChannel = panel.channelChoices[index].first
                }
            }
            RowLayout {
                Layout.fillWidth: true
                GraphBadge { visible: !!panel.selectedPath; kind: "vst" }
                ColumnLayout {
                    visible: !!panel.selectedPath
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 0
                    Label {
                        Layout.fillWidth: true
                        text: panel.selectedEffect?.name || panel.selectedPath.split(/[\\/]/).pop()
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        font.weight: Font.DemiBold
                        color: Theme.textPrimary
                    }
                    Label {
                        Layout.fillWidth: true
                        text: panel.selectedPath
                        textFormat: Text.PlainText
                        elide: Text.ElideLeft
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.fontMonoNormal
                        color: Theme.textSecondary
                        HoverHandler { id: pathHover }
                        Styled.ToolTip.visible: pathHover.hovered
                        Styled.ToolTip.text: text
                    }
                }
                ActionButton {
                    objectName: "vst-insert-add"
                    label: panel.nextLabel ? qsTr("Insérer avant %1").arg(panel.nextLabel) : qsTr("Insérer")
                    checked: true
                    enabled: !panel.choiceProblem
                    opacity: 1
                    contentItem: Label {
                        text: parent.text
                        color: parent.enabled ? Theme.onAccent : Theme.textSecondary
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        font.pixelSize: Theme.fontSmall
                    }
                    background: Shape {
                        id: insertBorder
                        ShapePath {
                            strokeWidth: Theme.radiusHair
                            strokeColor: insertBorder.parent.activeFocus ? Theme.focusRing : Theme.controlBorder
                            strokeStyle: panel.choiceProblem ? ShapePath.DashLine : ShapePath.SolidLine
                            fillColor: panel.choiceProblem ? "transparent" : Theme.accent
                            PathRectangle { x: Theme.radiusHair; y: x; width: Math.max(0, insertBorder.width - 2*x); height: Math.max(0, insertBorder.height - 2*y); radius: Theme.radiusSmall }
                        }
                    }
                    onClicked: panel.insertEffect(panel.selectedPath)
                }
                Label {
                    Layout.fillWidth: true
                    visible: !!panel.choiceProblem
                    color: Theme.textSecondary
                    font.pixelSize: Theme.fontSmall
                    wrapMode: Text.Wrap
                    objectName: "vst-add-reason"
                    text: panel.choiceProblem
                }
            }
            Label {
                Layout.fillWidth: true
                color: Theme.textSecondary
                font.pixelSize: Theme.fontSmall
                wrapMode: Text.Wrap
                visible: !panel.selectedPath
                text: qsTr("Aucun effet choisi. Choisissez-en un dans la liste ci-dessus, glissez-le depuis le catalogue ou parcourez un fichier.")
            }
            ActionButton {
                label: qsTr("Parcourir…")
                Accessible.name: qsTr("Parcourir les modules VST3 dans les dossiers autorisés")
                onClicked: browseMenu.popup()
                Menu {
                    id: browseMenu
                    MenuItem { text: qsTr("Choisir un fichier .vst3…"); onTriggered: file.open() }
                    MenuItem { text: qsTr("Choisir un module en dossier .vst3…"); onTriggered: bundle.open() }
                }
            }
        }
    }
    FolderDialog {
        id: bundle
        title: qsTr("Choisir le dossier du module .vst3")
        onAccepted: panel.chooseEffect(panel.client.localPath(selectedFolder), true)
    }
    FileDialog {
        id: file
        title: qsTr("Choisir un effet dans les dossiers VST3 autorisés")
        nameFilters: [qsTr("Modules VST3 (*.vst3)")]
        onAccepted: panel.chooseEffect(panel.client.localPath(selectedFile), true)
    }
}
