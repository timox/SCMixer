import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"
import SCMixer.Theme
import "../espace"

ColumnLayout {
    id: graph
    property var dspLibrary: null
    required property var routing
    required property var nodeTree
    required property var client
    required property var store
    required property bool running
    property string selectionKind: "root"
    property string selectionId: ""
    signal backRequested()
    property var initialPaneSizes: null
    signal paneSizesChanged(var sizes)
    spacing: 6

    function navigate(kind, id) {
        selectionKind = kind;
        selectionId = String(id);
    }
    function checkSelection() {
        const id = selectionId;
        if (selectionKind === "root") return;
        const groups = snapshot.groups;
        const hasRoute = groups.some(g => selectionKind === "target" ? g.id === id
            : selectionKind === "group" ? String(g.groupId) === id
            : g.lanes.some(l => selectionKind === "bus" ? l.id === id : l.nodes.some(n => String(n.id) === id)));
        const hasNode = (selectionKind === "group" || selectionKind === "synth")
            && snapshot.tree?.nodes.some(n => n.kind === selectionKind && String(n.nodeId) === id);
        if (!hasRoute && !hasNode) navigate("root", "");
    }

    SignalGraphSnapshot {
        id: snapshot
        routing: graph.routing
        nodeTree: graph.nodeTree
        store: graph.store
        running: graph.running
        onTreeChanged: graph.checkSelection()
        onGroupsChanged: graph.checkSelection()
    }
    onRunningChanged: if (!running) navigate("root", "")
    Component.onCompleted: back.forceActiveFocus()

    RowLayout {
        Layout.fillWidth: true
        ActionButton {
            id: back
            objectName: "signal-graph-back"
            label: qsTr("Retour")
            Accessible.name: qsTr("Retour aux traitements")
            onClicked: graph.backRequested()
        }
        Label {
            Layout.fillWidth: true
            text: qsTr("Graphe audio")
            color: Theme.title
            font.pixelSize: Theme.fontPanelTitle
            elide: Text.ElideRight
        }
        ActionButton {
            objectName: "signal-graph-refresh"
            label: qsTr("Actualiser")
            enabled: graph.running
            onClicked: snapshot.reload()
        }
    }

    Zone {
        id: split
        objectName: "signal-graph-split"
        Layout.fillWidth: true
        Layout.fillHeight: true
        readonly property bool compact: width < 720
        orientation: compact ? Qt.Vertical : Qt.Horizontal
        Component.onCompleted: if (graph.initialPaneSizes) restoreState(graph.initialPaneSizes)
        onResizingChanged: if (!resizing) graph.paneSizesChanged(saveState())
        SignalGraphTree {
            objectName: "graph-tree-pane"
            SplitView.minimumWidth: 140
            SplitView.preferredWidth: Math.min(290, split.width * 0.23)
            SplitView.minimumHeight: Math.min(68, split.height * 0.18)
            SplitView.preferredHeight: Math.min(180, split.height * 0.25)
            clip: true
            tree: snapshot.tree
            groups: snapshot.groups
            status: graph.running ? snapshot.treeStatus : qsTr("Moteur hors ligne")
            selectionKind: graph.selectionKind
            selectionId: graph.selectionId
            onNavigate: (kind, id) => graph.navigate(kind, id)
        }
        ColumnLayout {
            objectName: "graph-map-pane"
            SplitView.minimumWidth: 210
            SplitView.fillWidth: !split.compact
            SplitView.minimumHeight: Math.min(86, split.height * 0.26)
            SplitView.fillHeight: split.compact
            clip: true
            Label {
                Layout.fillWidth: true
                text: qsTr("Cheminement du signal")
                color: Theme.title
                font.pixelSize: Theme.fontTitle
                elide: Text.ElideRight
            }
            Label {
                Layout.fillWidth: true
                visible: !snapshot.groups.length
                text: graph.running ? snapshot.routingStatus || qsTr("Lecture du routage…") : qsTr("Moteur hors ligne")
                color: Theme.dim
                wrapMode: Text.Wrap
            }
            SignalRoutingMap {
                client: graph.client
                running: graph.running
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: snapshot.groups.length > 0
                groups: snapshot.groups
                links: snapshot.links
                tree: snapshot.tree
                selectionKind: graph.selectionKind
                selectionId: graph.selectionId
                onNavigate: (kind, id) => graph.navigate(kind, id)
            }
            Item { visible: !snapshot.groups.length; Layout.fillHeight: true }
        }
        GraphInspector {
            dspLibrary: graph.dspLibrary
            objectName: "graph-inspector-pane"
            SplitView.minimumWidth: 160
            SplitView.preferredWidth: Math.min(330, split.width * 0.25)
            SplitView.minimumHeight: Math.min(68, split.height * 0.18)
            SplitView.preferredHeight: Math.min(180, split.height * 0.24)
            clip: true
            tree: snapshot.tree
            groups: snapshot.groups
            links: snapshot.links
            client: graph.client
            store: graph.store
            selectionKind: graph.selectionKind
            selectionId: graph.selectionId
            onNavigate: (kind, id) => graph.navigate(kind, id)
        }
    }
}
