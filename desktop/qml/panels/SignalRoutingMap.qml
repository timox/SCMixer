import SCMixer.Style as Styled
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Shapes
import "../controls"
import SCMixer.Theme
import "GraphLayout.js" as GraphLayout

ColumnLayout {
    id: view
    required property var groups
    required property var links
    property var client: null
    property bool running: false
    property var tree: null
    property string selectionKind: "root"
    property string selectionId: ""
    signal navigate(string kind, string id)

    property string lastBus: ""
    readonly property string busId: selectionKind === "bus" ? selectionId :
        selectionKind === "synth" && links.some(e => e.busId === lastBus && (e.from === selectionId || e.to === selectionId)) ? lastBus : ""
    function inspectBus(id) {
        lastBus = id;
        navigate("bus", id);
    }
    function followSelection() {
        if (selectionKind === "bus") lastBus = selectionId;
        else if (!busId) lastBus = "";
        if (selectionKind === "root") {
            viewport.contentX = 0;
            viewport.contentY = 0;
            return;
        }
        const cell = diagram.cells.find(c => c.kind === selectionKind && c.id === selectionId);
        if (!cell) return;
        const x = sheet.xAt(cell.column) * zoom, y = sheet.yAt(cell.row) * zoom;
        viewport.contentX = Math.max(0, Math.min(x - 8, Math.max(viewport.contentX, x + viewport.cardWidth * zoom - viewport.width + 8)));
        viewport.contentY = Math.max(0, Math.min(y - 8, Math.max(viewport.contentY, y + viewport.cardHeight * zoom - viewport.height + 8)));
    }
    Timer { id: follow; interval: 0; onTriggered: view.followSelection() }
    onSelectionKindChanged: follow.restart()
    onSelectionIdChanged: follow.restart()
    readonly property string scopeKind: busId ? "bus" : ["synth", "group"].includes(selectionKind) ? selectionKind : "root"
    readonly property string scopeId: busId || (scopeKind === "root" ? "" : selectionId)
    readonly property var diagram: GraphLayout.project(groups, links, tree, scopeKind, scopeId, busId)
    readonly property var target: selectionKind === "target" ? groups.find(g => g.id === selectionId) : diagram.target
    property real zoom: 1
    spacing: 5

    GraphActivity {
        id: activity
        client: view.client
        active: activeFilter.checked && view.visible && view.running
    }
    onGroupsChanged: activity.clear()

    Flow {
        Layout.fillWidth: true
        spacing: 4
        ActionButton {
            objectName: "route-overview"
            enabled: view.selectionKind !== "root"
            label: qsTr("Vue d’ensemble")
            onClicked: view.navigate("root", "")
        }
        ActionButton { label: "−"; Accessible.name: qsTr("Réduire le zoom"); enabled: view.zoom > 0.6; onClicked: view.zoom = Math.max(0.6, view.zoom - 0.2) }
        ActionButton { label: "+"; Accessible.name: qsTr("Agrandir le zoom"); enabled: view.zoom < 1.8; onClicked: view.zoom = Math.min(1.8, view.zoom + 0.2) }
        CheckBox {
            id: activeFilter
            objectName: "route-active-circuits"
            enabled: view.running
            text: qsTr("Circuits actifs")
            Accessible.description: qsTr("Signale les crêtes détectées aux points mesurés. Les autres liaisons restent fines.")
        }
    }
    Flow {
        Layout.fillWidth: true
        visible: view.target?.lanes?.length > 0
        spacing: 4
        Repeater {
            model: view.target?.lanes || []
            delegate: ActionButton {
                required property var modelData
                objectName: "zoom-bus-" + modelData.id
                label: qsTr("Bus %1").arg(GraphLayout.busRange(modelData))
                Accessible.name: qsTr("Ouvrir %1").arg(modelData.label)
                enabled: view.selectionKind !== "bus" || view.selectionId !== modelData.id
                onClicked: view.inspectBus(modelData.id)
            }
        }
    }

    Flickable {
        id: viewport
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        readonly property real gap: 48
        readonly property real cardWidth: Math.max(88, Math.min(200,(width - 32 - gap) / 2))
        readonly property real step: cardWidth + gap
        readonly property int cardHeight: 50
        readonly property int rowHeight: 100
        contentWidth: Math.max(width, sheet.width * view.zoom)
        contentHeight: Math.max(height, sheet.height * view.zoom)
        ScrollBar.horizontal: Styled.ScrollBar {}
        ScrollBar.vertical: Styled.ScrollBar {}
        boundsBehavior: Flickable.StopAtBounds

        Item {
            id: sheet
            transformOrigin: Item.TopLeft
            scale: view.zoom
            width: 32 + view.diagram.columns * viewport.step - viewport.gap
            height: view.diagram.rows * viewport.rowHeight + 10
            function xAt(column) { return 16 + column * viewport.step }
            function yAt(row) { return 34 + row * viewport.rowHeight }

            Repeater {
                model: view.diagram.frames
                delegate: Rectangle {
                    id: frame
                    required property var modelData
                    x: sheet.xAt(modelData.left) - 8
                    y: sheet.yAt(modelData.top) - 28
                    width: viewport.cardWidth + 16 + (modelData.right - modelData.left) * viewport.step
                    height: viewport.cardHeight + 36 + (modelData.bottom - modelData.top) * viewport.rowHeight
                    radius: Theme.radiusXl
                    color: Qt.rgba(0.45,0.68,0.64, view.selectionKind === "group" && view.selectionId === modelData.id ? 0.17 : 0.055)
                    border.color: view.selectionKind === "group" && view.selectionId === modelData.id ? Theme.accent : Theme.line
                    ToolButton {
                        id: groupButton
                        objectName: "route-group-" + frame.modelData.id
                        anchors.left: parent.left
                        anchors.top: parent.top
                        width: parent.width; height: 27
                        enabled: frame.modelData.known
                        text: (frame.modelData.known ? qsTr("Groupe #%1 · ").arg(frame.modelData.id) : "") + frame.modelData.labels.join(" / ")
                        Accessible.name: text
                        onClicked: view.navigate("group", frame.modelData.id)
                        contentItem: RowLayout {
                            spacing: 5
                            GraphBadge { glyphRole: "group"; implicitWidth: 18; implicitHeight: 18 }
                            Label { text: groupButton.text; color: Theme.dim; font.pixelSize: Theme.fontSmall; Layout.fillWidth: true; elide: Text.ElideRight }
                        }
                    }
                }
            }

            Repeater {
                model: view.diagram.wires
                delegate: Shape {
                    id: cable
                    required property var modelData
                    objectName: "route-" + modelData.from + "-" + modelData.to
                    readonly property bool highlighted: (view.selectionKind === "bus" && view.selectionId === modelData.bus)
                        || (["target","synth"].includes(view.selectionKind) && [modelData.from,modelData.to].includes(view.selectionId))
                    readonly property real x1: sheet.xAt(modelData.writer.column) + viewport.cardWidth
                    readonly property real x2: sheet.xAt(modelData.reader.column)
                    readonly property real y1: sheet.yAt(modelData.writer.row) + viewport.cardHeight / 2
                    readonly property real y2: sheet.yAt(modelData.reader.row) + viewport.cardHeight / 2
                    readonly property real midX: (x1 + x2) / 2
                    readonly property real bend: y1 === y2 && modelData.reader.column - modelData.writer.column > 1 ? 46 : 0
                    readonly property real markT: 0.5 + (modelData.bundleIndex % 3) * 0.12
                    readonly property real otherT: 1 - markT
                    readonly property string level: activity.levelFor(modelData.writer, true)
                    z: highlighted || level === "sound" ? 1 : 0
                    width: sheet.width; height: sheet.height
                    ShapePath {
                        strokeColor: cable.highlighted ? Theme.dspHighlight : cable.level === "sound" ? Theme.ok : Theme.dim
                        strokeWidth: (cable.level === "sound" ? 4 : 1.35) / view.zoom
                        fillColor: "transparent"
                        startX: cable.x1; startY: cable.y1
                        PathCubic {
                            control1X: cable.midX; control1Y: cable.y1 + cable.bend
                            control2X: cable.midX; control2Y: cable.y2 + cable.bend
                            x: cable.x2; y: cable.y2
                        }
                    }
                    ToolButton {
                        objectName: "route-bus-" + cable.modelData.bus + "-" + cable.modelData.from + "-" + cable.modelData.to
                        width: 26; height: 26
                        x: Math.pow(cable.otherT,3)*cable.x1 + 3*cable.otherT*cable.markT*cable.midX + Math.pow(cable.markT,3)*cable.x2 - width/2
                        y: cable.otherT*cable.otherT*(1+2*cable.markT)*cable.y1 + cable.markT*cable.markT*(3-2*cable.markT)*cable.y2
                           + 3*cable.otherT*cable.markT*cable.bend - height/2
                        padding: 2
                        text: cable.modelData.busLabel
                        Accessible.name: qsTr("Inspecter %1").arg(text)
                        Styled.ToolTip.visible: hovered || visualFocus
                        Styled.ToolTip.text: activity.active ? text + "\n" + activity.description(cable.level) : text
                        contentItem: GraphBadge { glyphRole: "bus" }
                        onClicked: view.inspectBus(cable.modelData.bus)
                    }
                }
            }

            Repeater {
                model: view.diagram.cells
                delegate: Button {
                    id: tile
                    required property var modelData
                    objectName: "route-port-" + modelData.id
                    z: 2
                    x: sheet.xAt(modelData.column); y: sheet.yAt(modelData.row)
                    width: viewport.cardWidth; height: viewport.cardHeight
                    readonly property bool selected: view.selectionKind === modelData.kind && view.selectionId === modelData.id
                    readonly property string level: activity.levelFor(modelData, false)
                    text: modelData.label + "\n" + modelData.detail
                    Accessible.name: text
                    Accessible.selected: selected
                    Styled.ToolTip.visible: hovered || visualFocus
                    Styled.ToolTip.text: activity.active ? text + "\n" + activity.description(level) : text
                    onClicked: view.navigate(modelData.kind, modelData.id)
                    background: Rectangle {
                        radius: Theme.radiusLg; color: Theme.panel2
                        border.color: tile.visualFocus || tile.selected ? Theme.accent : tile.level === "sound" ? Theme.ok : Theme.line
                    }
                    contentItem: RowLayout {
                        spacing: 5
                        GraphBadge { glyphRole: tile.modelData.role }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            Label { text: tile.modelData.label; color: Theme.text; Layout.fillWidth: true; elide: Text.ElideRight }
                            Label { text: tile.modelData.detail; color: Theme.dim; font.pixelSize: Theme.fontSmall; Layout.fillWidth: true; elide: Text.ElideRight }
                        }
                    }
                }
            }
        }

        Label {
            x: 8; y: 8; width: Math.max(0, viewport.width - 16)
            visible: view.busId !== "" && !view.diagram.wires.length
            color: Theme.dim; wrapMode: Text.Wrap
            text: qsTr("Aucune liaison confirmée sur ce bus.")
        }
    }
}
