import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../controls"
import "../panels"
import SCMixer.Theme

// Carte de session et éditeur de l’étape sélectionnée. Le cadrage survit à la fermeture des réglages.
Item {
    id: tab
    property var vstCatalog: null
    property var vstInserts: null
    property var dspLibrary: null
    property var processingResources: null
    property var client: null
    property var store: null
    property var curves: null
    property var waveformStream: null
    property alias inlineMeasures: workspace.inlineMeasures
    property string scope: "source"
    property string sourceId: ""
    property string output: "master"
    property string notice: ""
    property bool editing: false
    property bool pendingFocus: false
    property var source: null
    property alias workspace: workspace

    readonly property var sources: store ? store.sources : null

    function settings(s) { return JSON.stringify([s.id, s.name, s.displayName, s.inputs, s.width, s.processing, s.variants, s.vizEnabled, s.vizIndex]); }
    function show(id) { notice = ""; scope = "source"; sourceId = id; refresh() }
    function showOutput(name) { notice = ""; scope = "output"; output = name }
    function followLane(lane) {
        pendingFocus = false
        if (lane.kind === "source" && lane.sourceId) show(lane.sourceId)
        else if (lane.kind === "output" && lane.outputId) showOutput(lane.outputId)
    }
    function focusTarget(id, isOutput, stage) {
        if (isOutput) showOutput(id)
        else show(id)
        pendingFocus = true
        applyFocus()
        editing = !!stage
        if (stage) workspace.pick(stage)
    }
    function applyFocus() {
        if (!pendingFocus || !laneLoader.item) return
        const lane = laneLoader.item.lanes.find(l => scope === "source" ? l.sourceId === sourceId : l.outputId === output)
        if (!lane) return
        pendingFocus = false
        laneLoader.item.openLane(lane.id)
    }
    function addProcessing() { editing = false; laneLoader.item?.openLibrary() }
    function closeEditor() {
        workspace.closeSheet()
        editing = false
        laneLoader.item?.forceActiveFocus()
    }
    function refresh() {
        if (!sources || sources.count === 0) {
            if (sourceId !== "")
                notice = "La source " + sourceId + " a été supprimée.";
            sourceId = "";
            source = null;
            return;
        }
        if (sourceId !== "" && sources.indexOf(sourceId) < 0)
            notice = "La source " + sourceId + " a été supprimée.";
        if (sourceId === "" || sources.indexOf(sourceId) < 0)
            sourceId = sources.get(0).id;
        // Les vumètres modifient le modèle en continu : la source n'est réaffectée que si ses réglages
        // changent ; les mesures sont lues à part.
        var next = sources.get(sources.indexOf(sourceId));
        if (!source || settings(next) !== settings(source))
            source = next;
    }

    onSourcesChanged: refresh()
    Component.onCompleted: refresh()
    Connections {
        target: tab.sources
        // Configuration seulement : les mesures (peakDb, rmsDb) ne relancent pas la vue (V10).
        function onConfigurationChanged() { tab.refresh() }
        function onModelReset() { tab.refresh() }
    }

    Loader {
        id: laneLoader
        anchors.fill: parent
        active: tab.visible
        onLoaded: Qt.callLater(tab.applyFocus)
        sourceComponent: LaneView {
            sourceModel: tab.sources
            vstCatalog: tab.vstCatalog
            vstInserts: tab.vstInserts
            dspLibrary: tab.dspLibrary
            resources: tab.processingResources
            client: tab.client
            running: tab.store?.engine.status === "running"
            parameters: tab.store?.parameters || ({})
            onLanesChanged: if (tab.pendingFocus) Qt.callLater(tab.applyFocus)
            onRootSelected: lane => tab.followLane(lane)
            onStageSelected: (lane, step) => {
                tab.followLane(lane)
                workspace.pick(step.stage)
                tab.editing = true
            }
        }
        enabled: !tab.editing
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.bgCanvas
        visible: tab.editing
        Shortcut {
            sequence: "Escape"
            enabled: tab.visible && tab.editing && !workspace.sheetRequest
            onActivated: tab.closeEditor()
        }
        ColumnLayout {
            anchors.fill: parent
            RowLayout {
                ActionButton {
                    objectName: "lane-close-editor"
                    text: qsTr("Retour à la carte")
                    onClicked: tab.closeEditor()
                }
                Label {
                    Layout.fillWidth: true
                    color: Theme.warn
                    elide: Text.ElideRight
                    text: tab.notice
                }
            }
            ProcessingWorkspace {
                dspLibrary: tab.dspLibrary
                waveformStream: tab.waveformStream
                id: workspace
                dspTarget: tab.scope === "source" ? (tab.source ? tab.processingResources?.source(tab.sourceId) : null)
                                                    : tab.processingResources?.output(tab.output)
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: tab.scope === "output" || tab.source !== null
                client: tab.client
                store: tab.store
                curves: tab.curves
                scope: tab.scope
                target: tab.scope === "source" ? tab.sourceId : tab.output
                source: tab.source
            }
        }
    }
}
