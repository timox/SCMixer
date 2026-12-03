import SCMixer.Style as Styled
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Shapes
import SCMixer.Theme

ColumnLayout {
    id: graph
    required property var client
    required property string synthDef
    readonly property string path: "/api/synthdefs/" + encodeURIComponent(synthDef) + "/graph"
    property var nodes: []
    property string status: ""
    property int selected: -1
    readonly property var current: nodes[selected]
    readonly property var destinations: {
        const outgoing = new Map();
        for (const n of nodes) {
            for (let i = 0; i < n.inputs.length; ++i) {
                const input = n.inputs[i];
                if (input.node === undefined) continue;
                if (!outgoing.has(input.node)) outgoing.set(input.node, []);
                outgoing.get(input.node).push({ index:n.id, port:i, sourcePort:input.output });
            }
        }
        return outgoing;
    }
    function load() {
        nodes = [];
        selected = -1;
        if (!client || !synthDef) {
            status = qsTr("Nom de SynthDef indisponible.");
            return;
        }
        status = qsTr("Lecture de la définition compilée…");
        client.getLatest(path);
    }
    Component.onCompleted: load()
    Connections {
        target: graph.client
        function onResponseReceived(method, path, body) {
            if (method !== "GET" || path !== graph.path || body?.synthDef !== graph.synthDef) return;
            graph.nodes = body.nodes || [];
            graph.selected = graph.nodes.length - 1;
            graph.status = graph.nodes.length ? "" : qsTr("Aucun UGen dans cette définition.");
        }
        function onRequestFailed(method, path, code, message) {
            if (method === "GET" && path === graph.path) graph.status = message || qsTr("Graphe indisponible.");
        }
    }

    RowLayout {
        Layout.fillWidth: true
        Label {
            text: qsTr("UGens compilés (%1)").arg(graph.nodes.length)
            color: Theme.title
        }
        Styled.ComboBox {
            id: picker
            objectName: "ugen-picker"
            Layout.fillWidth: true
            model: graph.nodes
            textRole: "name"
            currentIndex: graph.selected
            displayText: graph.current ? graph.current.name + "  #" + graph.current.id : ""
            Accessible.name: qsTr("UGen à inspecter")
            delegate: ItemDelegate {
                required property var modelData
                width: picker.width
                text: modelData.name + "  #" + modelData.id
            }
            onActivated: index => graph.selected = index
        }
    }
    Label {
        objectName: "ugen-status"
        Layout.fillWidth: true
        text: graph.status
        visible: text !== ""
        color: Theme.dim
        wrapMode: Text.Wrap
    }

    component Ports: ColumnLayout {
        id: ports
        required property bool incoming
        readonly property var rows: incoming ? graph.current?.inputs || [] : graph.destinations.get(graph.selected) || []
        spacing: 4
        Label {
            Layout.fillWidth: true
            text: ports.incoming ? qsTr("Entrées") : qsTr("Sorties utilisées")
            color: Theme.dim
            horizontalAlignment: Text.AlignHCenter
        }
        Item {
            id: area
            Layout.fillWidth: true
            Layout.fillHeight: true
            readonly property int gap: Math.min(20,width * 0.12)
            readonly property int pitch: 46
            ListView {
                id: list
                x: ports.incoming ? 0 : area.gap
                width: Math.max(0,area.width - area.gap)
                height: parent.height
                clip: true
                model: ports.rows
                ScrollBar.vertical: Styled.ScrollBar {}
                delegate: ItemDelegate {
                    id: portRow
                    required property var modelData
                    required property int index
                    readonly property int nodeIndex: (ports.incoming ? modelData.node : modelData.index) ?? -1
                    width: list.width
                    height: area.pitch - 4
                    enabled: nodeIndex >= 0
                    text: nodeIndex >= 0 ? graph.nodes[nodeIndex]?.name + "  #" + nodeIndex : String(modelData.value)
                    Accessible.name: text + ", " + portNumber.text
                    contentItem: Column {
                        Label { width: parent.width; text: portRow.text; elide: Text.ElideRight; color: Theme.text }
                        Label {
                            id: portNumber
                            width: parent.width
                            elide: Text.ElideRight
                            text: ports.incoming
                                ? (portRow.nodeIndex < 0 ? qsTr("Constante · entrée %1").arg(portRow.index) : qsTr("Sortie %1 → entrée %2").arg(portRow.modelData.output).arg(portRow.index))
                                : qsTr("Sortie %1 → entrée %2").arg(portRow.modelData.sourcePort).arg(portRow.modelData.port)
                            color: Theme.dim
                            font.pixelSize: Theme.fontSmall
                        }
                    }
                    onClicked: graph.selected = nodeIndex
                }
                spacing: 4
                onModelChanged: positionViewAtBeginning()
            }
            // Only connectors for the visible rows are instantiated, including large Control UGens.
            Item {
                x: ports.incoming ? list.width : 0
                width: area.gap
                height: area.height
                clip: true
                Repeater {
                    model: Math.min(ports.rows.length,Math.ceil(area.height / area.pitch) + 1)
                    delegate: Shape {
                        id: cable
                        required property int index
                        readonly property int row: Math.max(0, Math.floor(list.contentY / area.pitch)) + index
                        readonly property real portY: (row + 0.5) * area.pitch - list.contentY - 2
                        width: area.gap
                        height: area.height
                        visible: row < ports.rows.length && portY >= 0 && portY < height
                        ShapePath {
                            strokeColor: Theme.accent
                            strokeWidth: 1
                            fillColor: "transparent"
                            startX: ports.incoming ? 0 : area.gap
                            startY: cable.portY
                            PathLine { x: ports.incoming ? area.gap : 0; y: area.height / 2 }
                        }
                    }
                }
            }
        }
    }

    RowLayout {
        visible: !!graph.current
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 0
        Ports { incoming: true; Layout.fillWidth: true; Layout.preferredWidth: 160; Layout.fillHeight: true }
        ColumnLayout {
            Layout.preferredWidth: Math.min(150,graph.width / 4)
            Layout.fillHeight: true
            Label { text: qsTr("UGen"); color: Theme.dim; Layout.alignment: Qt.AlignHCenter }
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    height: focusLabel.implicitHeight + 20
                    color: Theme.panel2
                    border.color: Theme.accent
                    radius: Theme.radiusMd
                    Label {
                        id: focusLabel
                        anchors.centerIn: parent
                        width: parent.width - 8
                        text: graph.current ? graph.current.name + "  #" + graph.current.id + "\n" + graph.current.rate : ""
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WrapAnywhere
                        color: Theme.text
                    }
                }
            }
        }
        Ports { incoming: false; Layout.fillWidth: true; Layout.preferredWidth: 160; Layout.fillHeight: true }
    }
    Item { visible: !graph.current; Layout.fillHeight: true }
}
