pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Theme
import "../controls"
import "GraphNavigation.js" as Nav

ColumnLayout {
    id: graph
    objectName: "signal-graph-view"
    required property var topology
    required property var client
    required property var store
    required property var dspLibrary
    required property bool running
    signal backRequested()
    signal settingsRequested(var link)
    readonly property var snapshot: topology?.snapshot || ({})
    readonly property var modelIndex: Nav.index(snapshot)
    property string selectionKey: ""
    readonly property string selectedId: modelIndex.byId.has(selectionKey) ? selectionKey : modelIndex.root || ""
    readonly property var trail: Nav.path(modelIndex, selectedId)
    readonly property bool compact: width < Theme.graphCompactWidth
    property int detailLevel: 1
    property bool circuitsActive: false
    property bool drawerOpen: false
    property var folded: ({})
    readonly property bool canMoveBlocks: false
    readonly property string status: !client?.connected ? "disconnected" : !running ? "stopped" : topology?.status || "unavailable"
    readonly property string timestamp: snapshot.capturedAt ? Qt.formatTime(new Date(snapshot.capturedAt), "hh:mm:ss") : ""
    readonly property string statusLabel: {
        const captions = {disconnected:qsTr("Déconnecté"), stopped:qsTr("Moteur arrêté"), stale:qsTr("Relevé ancien"), unavailable:qsTr("Relevé indisponible")}
        if (status !== "running") return (captions[status] || qsTr("Relevé indisponible"))
            + (timestamp ? qsTr(" · dernier relevé %1").arg(timestamp) : "")
        return qsTr("Relevé %1 · %2 groupes · %3 bus").arg(timestamp)
            .arg((snapshot.groups || []).filter(g => g.parent != null).length).arg(snapshot.buses?.length || 0)
    }
    spacing: Theme.graphSectionGap
    function pick(id) {
        if (!modelIndex.byId.has(id)) return
        selectionKey = id
        if (drawerOpen) reveal()
    }
    function fold(id) { folded = Object.assign({}, folded, {[id]: !folded[id]}) }
    function toggleDrawer() {
        if (drawerOpen) drawerOpen = false
        else reveal()
    }
    function reveal() {
        const next = Object.assign({}, folded)
        for (const entry of trail.slice(0, -1)) delete next[entry.item.id]
        folded = next
        drawerOpen = true
        Qt.callLater(() => tree.reveal(selectedId))
    }
    property bool ready: false
    Component.onCompleted: {
        ready = true
        if (running) topology?.refresh()
    }
    onRunningChanged: if (ready && running) topology?.refresh()
    Connections {
        target: graph.running && graph.visible ? graph.client : null
        function onEventReceived(type, data) {
            if (type === "stateChanged") Qt.callLater(graph.refreshIfRunning)
        }
    }
    function refreshIfRunning() { if (running && visible) topology?.refresh() }
    GraphActivity {
        id: meter
        active: graph.visible && graph.status === "running" && graph.circuitsActive
        nodes: graph.snapshot.nodes || []
        client: graph.client
    }
    GraphToolbar {
        Layout.fillWidth: true
        compact: graph.compact
        drawerOpen: graph.drawerOpen
        running: graph.running
        status: graph.status
        statusLabel: graph.statusLabel
        error: graph.topology?.error || ""
        selectedId: graph.selectedId
        trail: graph.trail
        detailLevel: graph.detailLevel
        circuitsActive: graph.circuitsActive
        onPicked: id => graph.pick(id)
        onLevelPicked: level => graph.detailLevel = level
        onCircuitsToggled: value => graph.circuitsActive = value
        onRefreshRequested: graph.refreshIfRunning()
        onBackRequested: graph.backRequested()
        onDrawerToggled: graph.toggleDrawer()
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: Theme.graphControlGap
        ActionButton {
            visible: !graph.compact
            Layout.alignment: Qt.AlignTop
            Layout.fillHeight: true
            Layout.preferredWidth: Theme.graphDrawerWidth
            objectName: "graph-drawer-toggle"
            Accessible.name: qsTr("Arbre SC")
            Accessible.expanded: graph.drawerOpen
            label: graph.drawerOpen ? "‹" : "☰"
            contentItem: Label {
                text: graph.compact ? parent.label : qsTr("☰  Arbre SC")
                rotation: graph.compact ? 0 : -90
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                color: Theme.textSecondary
                font.pixelSize: Theme.fontSmall
            }
            onClicked: graph.toggleDrawer()
        }
        Item {
            id: main
            Layout.fillWidth: true
            Layout.fillHeight: true
            GridLayout {
                anchors.fill: parent
                columns: graph.compact ? 1 : 2
                rowSpacing: Theme.graphSectionGap
                columnSpacing: Theme.graphSectionGap
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumHeight: graph.compact ? main.height / 3 : 0
                    Layout.preferredHeight: main.height / 2
                    spacing: Theme.graphSectionGap
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        color: Theme.surfaceDeep
                        border.color: Theme.controlBorder
                        radius: Theme.radiusLg
                        SignalRoutingMap {
                            id: map
                            objectName: "graph-map-pane"
                            anchors.fill: parent
                            visible: !graph.compact
                            opacity: graph.status === "running" ? 1 : Theme.graphInactiveOpacity
                            snapshot: graph.snapshot
                            selectedId: graph.selectedId
                            detailLevel: graph.detailLevel
                            folded: graph.folded
                            activity: meter.levels
                            circuitsActive: graph.circuitsActive
                            onPicked: id => graph.pick(id)
                            onFoldRequested: id => graph.folded = Object.assign({}, graph.folded, {[id]: !map.diagram.frames.find(f => f.id === id)?.folded})
                        }
                        ListView {
                            id: busList
                            objectName: "graph-bus-list"
                            anchors.fill: parent
                            anchors.margins: Theme.graphControlGap
                            clip: true
                            visible: graph.compact
                            opacity: graph.status === "running" ? 1 : 0.55
                            model: visible ? (graph.snapshot.buses || []).slice().sort((a,b) => a.first-b.first || a.width-b.width) : []
                            ScrollBar.vertical: ScrollBar {}
                            delegate: ActionButton {
                                required property var modelData
                                width: busList.width
                                label: graph.modelIndex.byId.get(modelData.id).label
                                objectName: "graph-bus-" + modelData.id
                                onClicked: graph.pick(modelData.id)
                                background: Rectangle {
                                    color: graph.selectedId === parent.modelData.id ? Theme.busLane : "transparent"
                                    border.color: parent.visualFocus ? Theme.focusRing : Theme.controlBorder
                                }
                            }
                        }
                    }
                    GraphLegend {
                        objectName: "graph-legend"
                        Layout.fillWidth: true
                        visible: !graph.compact
                        kinds: map.visibleKinds
                        hasLane: map.hasLane
                        hasJunction: map.diagram.pins.length > 0
                        passages: graph.detailLevel === 0 && map.diagram.strokes.some(s => s.role === "trunk") ? Nav.unconnectedPassages(map.diagram) : -1
                        hasSelection: graph.trail.length > 0
                        states: {
                            const items = []
                            if (map.paths.accent) items.push({label:qsTr("Bus sélectionné"), color:Theme.accent, stroke:Theme.graphStrokeActive})
                            if (!graph.circuitsActive) return items
                            if (map.paths.sound) items.push({label:qsTr("Signal détecté"), color:Theme.stateOk, stroke:Theme.graphStrokeActive})
                            if (map.paths.silent) items.push({label:qsTr("Silence mesuré"), color:Theme.controlBorder, stroke:Theme.graphStroke})
                            if (map.paths.unknown) items.push({label:qsTr("Non mesuré"), color:Theme.controlBorder, stroke:Theme.graphStroke, dashed:true})
                            return items
                        }
                    }
                }
                GraphInspector {
                    id: inspector
                    objectName: "graph-inspector-pane"
                    Layout.preferredWidth: graph.compact ? main.width : Theme.graphInspectorWidth
                    Layout.fillWidth: graph.compact
                    Layout.fillHeight: true
                    Layout.preferredHeight: main.height / 2
                    modelIndex: graph.modelIndex
                    trail: graph.trail
                    selectedId: graph.selectedId
                    snapshot: graph.snapshot
                    store: graph.store
                    dspLibrary: graph.dspLibrary
                    onPicked: id => graph.pick(id)
                    onSettingsRequested: link => graph.settingsRequested(link)
                    onTreeRequested: graph.reveal()
                }
            }
            Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: Math.min(Theme.graphDrawerOpenWidth, parent.width)
                visible: graph.drawerOpen
                z: 1
                color: Theme.surfacePanel
                border.color: Theme.controlBorder
                SignalGraphTree {
                    id: tree
                    objectName: "graph-tree-pane"
                    anchors.fill: parent
                    anchors.margins: Theme.graphControlGap
                    modelIndex: graph.modelIndex
                    trail: graph.trail
                    folded: graph.folded
                    onPicked: id => { graph.pick(id); if (graph.compact) graph.drawerOpen = false }
                    onFoldRequested: id => graph.fold(id)
                }
            }
        }
    }
}
