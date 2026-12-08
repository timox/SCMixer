pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Theme
import "../controls"
import "../espace"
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
    property bool circuitsActive: true
    property alias drawerOpen: treePanel.ouvert
    property alias inspectorOpen: inspectorPanel.ouvert
    readonly property bool detachedPanels: treePanel.flottant || inspectorPanel.flottant
    property bool compactBusList: false
    property var folded: ({})
    readonly property bool canMoveBlocks: status === "running" && snapshot.moveSupported === true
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
        const hidden = trail.slice(0, -1).filter(entry => folded[entry.item.id])
        if (hidden.length) {
            const next = Object.assign({}, folded)
            for (const entry of hidden) delete next[entry.item.id]
            folded = next
        }
        drawerOpen = true
        treeReveal.restart()
    }
    Timer { id:treeReveal; interval:0; onTriggered:tree.reveal(graph.selectedId) }
    property bool ready: false
    Component.onCompleted: {
        ready = true
        if (running) topology?.refresh()
    }
    onRunningChanged: if (ready && running) topology?.refresh()
    Connections {
        target: graph.running && (graph.visible || graph.detachedPanels) ? graph.client : null
        function onEventReceived(type, data) {
            if (type === "stateChanged") Qt.callLater(graph.refreshIfRunning)
        }
    }
    function refreshIfRunning() { if (running && (visible || detachedPanels)) topology?.refresh() }
    function moveKey(direction) {
        if (move.targets.length) move.cycle(direction)
        else move.begin(selectedId,direction)
    }
    Repeater {
        model: ["Ctrl+Shift+Left","Ctrl+Shift+Up","Ctrl+Shift+Right","Ctrl+Shift+Down"]
        delegate: Item {
            id: binding
            required property int index
            required property string modelData
            visible: false
            Shortcut {
                sequence: binding.modelData
                enabled: graph.visible && graph.canMoveBlocks && !move.busy
                onActivated: graph.moveKey(binding.index < 2 ? -1 : 1)
            }
        }
    }
    Shortcut {
        sequences: ["Return","Enter"]
        enabled: graph.visible && (move.phase === "preview" || move.phase === "confirm")
        onActivated: { if (move.phase === "preview") move.confirm(); else move.apply() }
    }
    Shortcut {
        sequence: "Escape"
        enabled: graph.visible && move.visible && !move.busy
        onActivated: move.clear()
    }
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
        inspectorOpen: graph.inspectorOpen
        compactBusList: graph.compactBusList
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
        onBusListToggled: value => graph.compactBusList = value
        onInspectorToggled: graph.inspectorOpen = !graph.inspectorOpen
    }
    component DrawerButton: ActionButton {
        id: button
        required property string title
        required property bool expanded
        required property bool rightSide
        visible: !graph.compact
        Layout.fillHeight: true
        Layout.preferredWidth: Theme.graphDrawerWidth
        Accessible.name: title
        Accessible.expanded: expanded
        label: title
        contentItem: Label {
            text: (button.expanded ? "▾  " : "▸  ") + button.title
            rotation: button.rightSide ? 90 : -90
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            color: Theme.textSecondary
            font.pixelSize: Theme.fontSmall
        }
    }
    Item {
        id: main
        Layout.fillWidth: true
        Layout.fillHeight: true
        RowLayout {
            anchors.fill: parent
            spacing: Theme.graphControlGap
            DrawerButton {
                objectName: "graph-drawer-toggle"
                title: qsTr("Arbre SC")
                expanded: graph.drawerOpen
                rightSide: false
                onClicked: graph.toggleDrawer()
            }
            Zone {
                id: split
                objectName: "graph-split"
                Layout.fillWidth: true
                Layout.fillHeight: true
                orientation: graph.compact ? Qt.Vertical : Qt.Horizontal
                Panneau {
                    id: treePanel
                    objectName: "graph-tree-panel"
                    titre: qsTr("Arbre SC")
                    echangeable: false
                    SplitView.minimumWidth: Math.min(140, split.width / 4)
                    SplitView.preferredWidth: Math.min(Theme.graphDrawerOpenWidth, split.width / 4)
                    SplitView.maximumWidth: Math.max(SplitView.minimumWidth, split.width / 2)
                    SplitView.preferredHeight: split.height / 3
                    SignalGraphTree {
                        id: tree
                        objectName: "graph-tree-pane"
                        anchors.fill: parent
                        anchors.margins: Theme.graphControlGap
                        modelIndex: graph.modelIndex
                        trail: graph.trail
                        folded: graph.folded
                        onPicked: id => { graph.pick(id); if (graph.compact && !treePanel.flottant) graph.drawerOpen = false }
                        onFoldRequested: id => graph.fold(id)
                    }
                }
                ColumnLayout {
                    SplitView.fillWidth: true
                    SplitView.fillHeight: true
                    SplitView.minimumHeight: Math.min(120, split.height / 3)
                    SplitView.minimumWidth: Math.min(160, split.width / 3)
                    spacing: Theme.graphSectionGap
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        color: Theme.surfaceDeep
                        border.color: Theme.controlBorder
                        radius: Theme.radiusLg
                        SignalRoutingMap {
                            id: map
                            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                            flickableDirection: Flickable.HorizontalAndVerticalFlick
                            activeFocusOnTab: true
                            function pan(dx, dy) {
                                contentX = Math.max(0, Math.min(contentWidth - width, contentX + dx))
                                contentY = Math.max(0, Math.min(contentHeight - height, contentY + dy))
                            }
                            Keys.onLeftPressed: pan(-width / 4, 0)
                            Keys.onRightPressed: pan(width / 4, 0)
                            Keys.onUpPressed: pan(0, -height / 4)
                            Keys.onDownPressed: pan(0, height / 4)
                            objectName: "graph-map-pane"
                            anchors.fill: parent
                            visible: !graph.compact || !graph.compactBusList
                            opacity: graph.status === "running" ? 1 : Theme.graphInactiveOpacity
                            snapshot: graph.snapshot
                            movePanel: move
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
                            visible: graph.compact && graph.compactBusList
                            opacity: graph.status === "running" ? 1 : 0.55
                            model: visible ? (graph.snapshot.buses || []).slice().sort((a,b) => a.first-b.first || a.width-b.width) : []
                            ScrollBar.vertical: ScrollBar {}
                            delegate: RowLayout {
                                id: busRow
                                required property var modelData
                                width: busList.width
                                ActionButton {
                                    Layout.fillWidth: true
                                    label: graph.modelIndex.byId.get(busRow.modelData.id).label
                                    objectName: "graph-bus-" + busRow.modelData.id
                                    onClicked: graph.pick(busRow.modelData.id)
                                    background: Rectangle {
                                        color: graph.selectedId === busRow.modelData.id ? Theme.busLane : "transparent"
                                        border.color: parent.visualFocus ? Theme.focusRing : Theme.controlBorder
                                    }
                                }
                                ActionButton {
                                    label: qsTr("Déplacer…")
                                    visible: graph.canMoveBlocks
                                    enabled: !move.busy
                                    onClicked: busMoves.popup()
                                    Menu {
                                        id: busMoves
                                        Repeater {
                                            model: [...new Set([...(busRow.modelData.writers || []),...(busRow.modelData.readers || [])])]
                                            delegate: MenuItem {
                                                required property string modelData
                                                text: graph.modelIndex.byId.get(modelData)?.label || modelData
                                                enabled: !move.denials[modelData]
                                                onTriggered: { graph.pick(modelData); move.begin(modelData,1) }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    GraphMovePanel {
                        id: move
                        Layout.fillWidth: true
                        available: graph.canMoveBlocks
                        revision: graph.snapshot.revision || ""
                        resource: graph.topology
                        modelIndex: graph.modelIndex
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
                            if (Object.values(meter.levels).includes(true)) items.push({label:qsTr("Signal détecté"), color:Theme.stateOk, stroke:Theme.graphStrokeActive})
                            if (map.paths.silent) items.push({label:qsTr("Silence mesuré"), color:Theme.controlBorder, stroke:Theme.graphStroke})
                            if (map.paths.unknown) items.push({label:qsTr("Non mesuré"), color:Theme.controlBorder, stroke:Theme.graphStroke, dashed:true})
                            return items
                        }
                    }
                }
                Panneau {
                    id: inspectorPanel
                    objectName: "graph-inspector-panel"
                    titre: qsTr("Inspecteur")
                    echangeable: false
                    SplitView.minimumWidth: Math.min(160, split.width / 4)
                    SplitView.preferredWidth: Math.min(Theme.graphInspectorWidth, split.width / 4)
                    SplitView.maximumWidth: Math.max(SplitView.minimumWidth, split.width / 2)
                    SplitView.preferredHeight: split.height / 3
                    GraphInspector {
                        id: inspector
                        objectName: "graph-inspector-pane"
                        anchors.fill: parent
                        modelIndex: graph.modelIndex
                        trail: graph.trail
                        selectedId: graph.selectedId
                        snapshot: graph.snapshot
                        spectrumResource: graph.status === "running" ? graph.topology : null
                        store: graph.store
                        dspLibrary: graph.dspLibrary
                        onPicked: id => graph.pick(id)
                        onSettingsRequested: link => graph.settingsRequested(link)
                        onTreeRequested: graph.reveal()
                    }
                }
            }
            DrawerButton {
                objectName: "graph-inspector-toggle"
                title: qsTr("Inspecteur")
                expanded: graph.inspectorOpen
                rightSide: true
                onClicked: graph.inspectorOpen = !graph.inspectorOpen
            }
        }
    }
}
