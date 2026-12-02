import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"
import "../controls/Theme.js" as Theme

ColumnLayout {
    id: graph
    required property var client
    required property bool running
    signal backRequested()
    readonly property string path: "/api/signal-graph"
    property var groups: []
    property var links: []
    property string selectedId: ""
    readonly property var endpoints: {
        const names = new Map();
        for (const group of groups)
            for (const lane of group.lanes)
                for (const node of lane.nodes)
                    names.set(node.id, group.label + " · " + node.label);
        return names;
    }
    property string message: ""
    property bool loading: false
    property bool pending: false
    property bool ready: false
    spacing: 8

    function reload() {
        if (!running || !visible || !client) return;
        if (loading) {
            pending = true;
            return;
        }
        loading = true;
        client.getLatest(path);
    }

    function finishRead() {
        loading = false;
        if (pending) coalesce.restart();
        pending = false;
    }

    function clearGraph(reason) {
        groups = [];
        links = [];
        selectedId = "";
        message = reason;
    }

    Component.onCompleted: {
        ready = true;
        Qt.callLater(reload);
        back.forceActiveFocus();
    }
    onRunningChanged: {
        if (!running) {
            pending = false;
            loading = false;
            coalesce.stop();
            clearGraph(qsTr("Graphe indisponible"));
        } else if (ready)
            reload();
    }

    Timer {
        id: coalesce
        interval: 120
        onTriggered: graph.reload()
    }
    Connections {
        target: graph.client
        function onEventReceived(type, data) {
            if (graph.running && type === "stateChanged" && !coalesce.running)
                coalesce.start();
        }
        function onResponseReceived(method, path, body) {
            if (method !== "GET" || path !== graph.path || !graph.running)
                return;
            graph.finishRead();
            if (body?.status !== "running" || !Number.isInteger(body.groups?.length)) {
                graph.clearGraph(qsTr("Graphe indisponible"));
                return;
            }
            const groups = Array.from(body.groups);
            if (JSON.stringify(graph.groups) !== JSON.stringify(groups))
                graph.groups = groups;
            graph.message = body.groups.length ? "" : qsTr("Aucun groupe confirmé.");
            const links = Array.from(body.connections || []);
            if (JSON.stringify(graph.links) !== JSON.stringify(links)) graph.links = links;
            if (!graph.endpoints.has(graph.selectedId)) graph.selectedId = "";
        }
        function onRequestFailed(method, path, code, message) {
            if (method === "GET" && path === graph.path) {
                graph.finishRead();
                graph.clearGraph(message || qsTr("Graphe indisponible"));
            }
        }
    }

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
            onClicked: graph.reload()
        }
    }

    Label {
        Layout.fillWidth: true
        visible: graph.groups.length === 0
        text: !graph.running ? qsTr("Graphe indisponible · moteur hors ligne")
                            : graph.message || qsTr("Lecture du graphe…")
        wrapMode: Text.Wrap
        color: Theme.dim
    }
    ListView {
        id: groupsView
        Layout.fillWidth: true
        Layout.fillHeight: true
        model: graph.groups
        spacing: 8
        clip: true
        ScrollBar.vertical: ScrollBar { id: bar }
        delegate: Rectangle {
            id: groupCard
            required property var modelData
            width: groupsView.width - bar.implicitWidth
            height: groupColumn.implicitHeight + 20
            radius: 5
            color: Theme.panel
            border.color: Theme.line
            Column {
                id: groupColumn
                x: 10; y: 10
                width: groupCard.width - 20
                spacing: 10
                Label {
                    width: parent.width
                    text: groupCard.modelData.label
                    color: Theme.title
                    font.pixelSize: Theme.fontTitle
                    font.bold: true
                    wrapMode: Text.Wrap
                }
                Repeater {
                    model: groupCard.modelData.lanes
                    delegate: SignalGraphLane {
                        required property var modelData
                        width: groupColumn.width
                        bus: modelData
                        links: graph.links
                        endpoints: graph.endpoints
                        selectedId: graph.selectedId
                        onPicked: nodeId => graph.selectedId = nodeId
                    }
                }
            }
        }
    }
}
