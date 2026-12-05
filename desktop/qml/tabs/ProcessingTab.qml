import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../controls"
import "../controls/Contract.js" as Contract
import "../panels"
import SCMixer.Theme

// Onglet Traitements : à gauche les sources puis les sorties Master et Cue ; à droite la chaîne de
// traitement de l'élément choisi, un étage à la fois avec son graphe (ProcessingWorkspace).
// Sans choix, la première source est affichée. Si la source choisie disparaît (preset, autre fenêtre),
// un message l'indique et la première source restante est affichée.
Item {
    id: tab
    signal insertRequested(string sourceId, string instanceId)
    property var dspLibrary: null
    property var overviewResource: null
    property var processingResources: null
    property var signalTopology: null
    property var client: null
    property var store: null
    property var curves: null
    property var waveformStream: null
    property alias inlineMeasures: workspace.inlineMeasures
    property string scope: "source"
    property string sourceId: ""
    property string output: "master"
    property string notice: ""
    property bool showOverview: true
    property bool showLanes: false
    property bool showSignalGraph: false
    property var source: null
    property alias workspace: workspace

    readonly property var sources: store ? store.sources : null

    function settings(s) { return JSON.stringify([s.id, s.name, s.displayName, s.inputs, s.width, s.processing, s.variants, s.vizEnabled, s.vizIndex]); }
    function show(id) { notice = ""; showLanes = false; showSignalGraph = false; showOverview = false; scope = "source"; sourceId = id; refresh(); }
    function showOutput(name) { notice = ""; showLanes = false; showSignalGraph = false; showOverview = false; scope = "output"; output = name; }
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
        function onRowsInserted() { tab.refresh() }
        function onRowsRemoved() { tab.refresh() }
        function onModelReset() { tab.refresh() }
        function onDataChanged() { tab.refresh() }
    }

    component RailItem: Rectangle {
        id: item
        property string title: ""
        property string detail: ""
        property bool current: false
        signal picked()
        implicitWidth: 180
        implicitHeight: detail !== "" ? 42 : 32
        radius: Theme.radiusMd
        color: current ? Theme.panel2 : "transparent"
        border.color: current ? Theme.accent : "transparent"
        Column {
            x: 10
            anchors.verticalCenter: parent.verticalCenter
                    Text { text: item.title; color: Theme.text; font.pixelSize: Theme.fontNormal; font.bold: item.current }
            Text { visible: item.detail !== ""; text: item.detail; color: Theme.dim; font.pixelSize: Theme.fontSmall }
        }
        MouseArea { anchors.fill: parent; onClicked: item.picked() }
    }

    RowLayout {
        anchors.fill: parent
        anchors.margins: 10
        spacing: 10

        Rectangle {
            visible: !tab.showSignalGraph && !tab.showLanes
            Layout.preferredWidth: 200
            Layout.fillHeight: true
            color: Theme.panel; radius: Theme.radiusXl; border.color: Theme.line
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 6
                spacing: 4
                Button {
                    objectName: "pick-overview"
                    Layout.fillWidth: true
                    text: qsTr("Vue d’ensemble")
                    highlighted: tab.showOverview
                    onClicked: tab.showOverview = true
                }
                Button {
                    id: laneButton
                    objectName: "pick-lanes"
                    Layout.fillWidth: true
                    text: qsTr("Couloirs")
                    onClicked: tab.showLanes = true
                }
                Button {
                    id: graphButton
                    objectName: "pick-signal-graph"
                    Layout.fillWidth: true
                    text: qsTr("Graphe audio")
                    onClicked: tab.showSignalGraph = true
                }
                Text { text: "SOURCES"; color: Theme.dim; font.pixelSize: Theme.fontSmall; font.letterSpacing: 1; leftPadding: 4 }
                ListView {
                    id: sourceList
                    objectName: "list-processing-sources"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 2
                    model: tab.sources
                    ScrollBar.vertical: Styled.ScrollBar {}
                    delegate: RailItem {
                        required property var model
                        objectName: "pick-" + model.sourceId
                        width: sourceList.width
                        title: model.name
                        detail: model.sourceId + " · " + Contract.inputSummary(model.inputs)
                        current: !tab.showOverview && tab.scope === "source" && model.sourceId === tab.sourceId
                        onPicked: tab.show(model.sourceId)
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: !tab.sources || tab.sources.count === 0
                        text: "Aucune source"
                        color: Theme.dim
                        font.pixelSize: Theme.fontSmall
                    }
                }
                Text { text: "SORTIES"; color: Theme.dim; font.pixelSize: Theme.fontSmall; font.letterSpacing: 1; leftPadding: 4 }
                RailItem {
                    objectName: "pick-master"
                    Layout.fillWidth: true
                    title: "Master"
                    detail: Contract.outputChannelsLabel(tab.store?.outputChannels, "master")
                    current: !tab.showOverview && tab.scope === "output" && tab.output === "master"
                    onPicked: tab.showOutput("master")
                }
                RailItem {
                    objectName: "pick-cue"
                    Layout.fillWidth: true
                    title: "Cue"
                    detail: Contract.outputChannelsLabel(tab.store?.outputChannels, "cue")
                    current: !tab.showOverview && tab.scope === "output" && tab.output === "cue"
                    onPicked: tab.showOutput("cue")
                }
            }
        }

        ColumnLayout {
            visible: !tab.showSignalGraph && !tab.showLanes
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 6
            ProcessingOverview {
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: tab.showOverview
                resource: tab.overviewResource
                store: tab.store
                connected: tab.client?.connected === true
                onStageSelected: function (scope, target, stage) {
                    if (scope === "output")
                        tab.showOutput(target);
                    else
                        tab.show(target);
                    workspace.pick(stage);
                }
            }
            Text {
                visible: !tab.showOverview && tab.notice !== ""
                Layout.fillWidth: true
                text: tab.notice
                color: Theme.warn
                font.pixelSize: Theme.fontSmall
                elide: Text.ElideRight
            }
            ProcessingWorkspace {
                dspLibrary: tab.dspLibrary
                waveformStream: tab.waveformStream
                id: workspace
                dspTarget: tab.scope === "source" ? (tab.source ? tab.processingResources?.source(tab.sourceId) : null)
                                                    : tab.processingResources?.output(tab.output)
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: !tab.showOverview && (tab.scope === "output" || tab.source !== null)
                client: tab.client
                store: tab.store
                curves: tab.curves
                scope: tab.scope
                target: tab.scope === "source" ? tab.sourceId : tab.output
                source: tab.source
            }
        }
        Loader {
            Layout.fillWidth: true
            Layout.fillHeight: true
            active: tab.showLanes && tab.visible
            visible: active
            sourceComponent: LaneView {
                resources: tab.processingResources
                client: tab.client
                running: tab.store?.engine.status === "running"
                parameters: tab.store?.parameters || ({})
                onBackRequested: { tab.showLanes = false; laneButton.forceActiveFocus() }
                onStageSelected: (lane, step) => {
                    if (lane.kind === "source") tab.show(lane.sourceId)
                    else if (lane.kind === "output") tab.showOutput(lane.outputId)
                    workspace.pick(step.stage)
                }
            }
        }
        Loader {
            Layout.fillWidth: true
            Layout.fillHeight: true
            active: tab.showSignalGraph && tab.visible
            visible: active
            sourceComponent: SignalGraphView {
                dspLibrary: tab.dspLibrary
                topology: tab.signalTopology
                onSettingsRequested: link => {
                    if (link.scope === "insert") { tab.insertRequested(link.target, link.instanceId); return }
                    if (link.scope === "source") tab.show(link.target)
                    else if (link.scope === "output") tab.showOutput(link.target)
                    else return
                    workspace.pick(link.stage)
                }
                store: tab.store
                client: tab.client
                running: tab.store?.engine.status === "running" && tab.client?.connected === true
                onBackRequested: {
                    tab.showSignalGraph = false;
                    graphButton.forceActiveFocus();
                }
            }
        }
    }
}
