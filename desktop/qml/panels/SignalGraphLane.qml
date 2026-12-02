import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Shapes
import "../controls/Theme.js" as Theme

// Chaque arête provient de la projection API. Une autre ligne est représentée
// par un port nommé pour garder sa destination lisible même hors du viewport.
Column {
    id: lane
    required property var bus
    required property var links
    required property var endpoints
    required property string selectedId
    signal picked(string nodeId)
    spacing: 5
    readonly property bool compact: width < 430
    // Les trajets supplémentaires partagent les rails ; les ports des nœuds restent distincts.
    readonly property int railCount: Math.min(diagram.detours, 4)

    readonly property var diagram: {
        const local = new Map(bus.nodes.map((node, i) => [node.id, i]));
        const incoming = [], outgoing = [], edges = [];
        for (const link of links) {
            const hereFrom = local.has(link.from), hereTo = local.has(link.to);
            if ((!hereFrom && !hereTo) || !endpoints.has(link.from) || !endpoints.has(link.to)) continue;
            const key = JSON.stringify([link.from, link.to, link.busId]);
            const from = hereFrom ? link.from : "from:" + key;
            const to = hereTo ? link.to : "to:" + key;
            if (!hereFrom) incoming.push({ id: from, label: qsTr("Depuis %1").arg(endpoints.get(link.from)), port: true });
            if (!hereTo) outgoing.push({ id: to, label: qsTr("Vers %1").arg(endpoints.get(link.to)), port: true });
            edges.push({ from, to, link });
        }
        const cards = incoming.concat(Array.from(bus.nodes), outgoing);
        const indices = new Map(cards.map((card, i) => [card.id, i]));
        let detours = 0;
        const paths = edges.map(e => {
            const start = indices.get(e.from), end = indices.get(e.to);
            return { link: e.link, start, end, rail: end === start + 1 ? 0 : ++detours };
        });
        return { cards, edges: paths, detours };
    }

    Label {
        width: lane.width
        text: lane.bus.label + " · " + (lane.bus.width === 1 ? qsTr("1 canal") : qsTr("%1 canaux").arg(lane.bus.width))
        wrapMode: Text.Wrap
        color: Theme.dim
    }
    Flickable {
        id: viewport
        width: lane.width
        readonly property real gap: lane.compact ? 14 : 32
        readonly property real cardHeight: 40
        readonly property real cardWidth: lane.compact ? Math.max(12, width - 18 - 9 * lane.railCount)
            : Math.min(196, Math.max(108, (width - 18 - Math.max(0, cards.count - 1) * gap) / Math.max(1, cards.count)))
        contentWidth: lane.compact ? width : Math.max(width, 18 + cards.count * (cardWidth + gap) - gap)
        contentHeight: lane.compact ? Math.max(cardHeight, cards.count * (cardHeight + gap) - gap) + 10 : cardHeight + 20 + 9 * lane.railCount
        height: contentHeight
        clip: true
        interactive: !lane.compact && contentWidth > width
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.horizontal: ScrollBar { policy: viewport.interactive ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }

        Repeater {
            model: lane.diagram.edges
            delegate: Shape {
                id: wire
                required property var modelData
                objectName: "signal-link-" + modelData.link.from + "-" + modelData.link.to
                width: viewport.contentWidth
                height: viewport.contentHeight
                readonly property var a: cards.count > modelData.start ? cards.itemAt(modelData.start) : null
                readonly property var b: cards.count > modelData.end ? cards.itemAt(modelData.end) : null
                visible: !!a && !!b
                readonly property real ax: a ? a.x + a.outlet.x + a.outlet.width / 2 : 0
                readonly property real ay: a ? a.y + a.outlet.y + a.outlet.height / 2 : 0
                readonly property real bx: b ? b.x + b.inlet.x + b.inlet.width / 2 : 0
                readonly property real by: b ? b.y + b.inlet.y + b.inlet.height / 2 : 0
                readonly property int rail: modelData.rail === 0 ? 0 : 1 + (modelData.rail - 1) % lane.railCount
                readonly property real gutter: lane.compact ? 9 + viewport.cardWidth + 9 * rail : 7 + viewport.cardHeight + 9 * rail
                readonly property point railStart: lane.compact ? Qt.point(gutter, ay + viewport.gap / 2)
                                                               : Qt.point(ax + viewport.gap / 2, gutter)
                readonly property point railEnd: lane.compact ? Qt.point(gutter, by - viewport.gap / 2)
                                                             : Qt.point(bx - viewport.gap / 2, gutter)
                ShapePath {
                    strokeColor: Theme.accent
                    strokeWidth: 2
                    fillColor: "transparent"
                    startX: wire.ax; startY: wire.ay
                    PathCubic {
                        control1X: lane.compact ? wire.ax : wire.ax + viewport.gap / 3
                        control1Y: lane.compact ? wire.ay + viewport.gap / 3 : wire.ay
                        control2X: wire.rail ? wire.railStart.x : (lane.compact ? wire.bx : (wire.ax + wire.bx) / 2)
                        control2Y: wire.rail ? wire.railStart.y : (lane.compact ? (wire.ay + wire.by) / 2 : wire.by)
                        x: wire.rail ? wire.railStart.x : wire.bx
                        y: wire.rail ? wire.railStart.y : wire.by
                    }
                    PathLine {
                        x: wire.rail ? wire.railEnd.x : wire.bx
                        y: wire.rail ? wire.railEnd.y : wire.by
                    }
                    PathCubic {
                        control1X: wire.rail ? wire.railEnd.x : wire.bx
                        control1Y: wire.rail ? wire.railEnd.y : wire.by
                        control2X: wire.rail && !lane.compact ? wire.bx - viewport.gap / 3 : wire.bx
                        control2Y: wire.rail && lane.compact ? wire.by - viewport.gap / 3 : wire.by
                        x: wire.bx; y: wire.by
                    }
                }
            }
        }
        Repeater {
            id: cards
            model: lane.diagram.cards
            delegate: Item {
                id: card
                required property int index
                required property var modelData
                readonly property bool remote: modelData.port === true
                readonly property alias inlet: inputDot
                readonly property alias outlet: outputDot
                x: 9 + (lane.compact ? 0 : index * (width + viewport.gap))
                y: 5 + (lane.compact ? index * (height + viewport.gap) : 0)
                width: viewport.cardWidth
                height: viewport.cardHeight
                Button {
                    id: button
                    anchors.fill: parent
                    objectName: card.remote ? "" : "signal-node-" + card.modelData.id
                    readonly property bool selected: !card.remote && card.modelData.id === lane.selectedId
                    text: (card.modelData.kind === "vst3" ? "VST3 · " : "") + card.modelData.label
                    focusPolicy: card.remote ? Qt.NoFocus : Qt.StrongFocus
                    Accessible.role: card.remote ? Accessible.StaticText : Accessible.Button
                    Accessible.name: text + ", " + lane.bus.label
                    Accessible.selected: selected
                    onClicked: if (!card.remote) lane.picked(card.modelData.id)
                    onActiveFocusChanged: if (activeFocus && viewport.interactive) {
                        viewport.contentX = Math.max(0, Math.min(viewport.contentX, card.x));
                        if (card.x + card.width > viewport.contentX + viewport.width)
                            viewport.contentX = card.x + card.width - viewport.width;
                    }
                    background: Rectangle {
                        color: card.remote ? Theme.bg : Theme.panel2
                        radius: card.remote ? height / 2 : 4
                        border.color: button.activeFocus || button.selected ? Theme.accent : Theme.line
                        border.width: button.activeFocus || button.selected ? 2 : 1
                    }
                    contentItem: Label {
                        text: button.text
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        verticalAlignment: Text.AlignVCenter
                        horizontalAlignment: Text.AlignHCenter
                        font.pixelSize: Theme.fontSmall
                        color: card.remote ? Theme.accent : Theme.text
                    }
                    ToolTip.visible: hovered
                    ToolTip.text: text
                }
                Rectangle {
                    id: inputDot
                    objectName: "signal-in-" + card.modelData.id
                    width: 7; height: 7; radius: 4; color: Theme.accent
                    visible: lane.diagram.edges.some(e => e.end === card.index)
                    x: (lane.compact ? card.width / 2 : 0) - width / 2
                    y: (lane.compact ? 0 : card.height / 2) - height / 2
                }
                Rectangle {
                    id: outputDot
                    objectName: "signal-out-" + card.modelData.id
                    width: 7; height: 7; radius: 4; color: Theme.accent
                    visible: lane.diagram.edges.some(e => e.start === card.index)
                    x: (lane.compact ? card.width / 2 : card.width) - width / 2
                    y: (lane.compact ? card.height : card.height / 2) - height / 2
                }
            }
        }
    }
    Repeater {
        model: lane.bus.nodes.filter(node => node.id === lane.selectedId)
        delegate: Label {
            required property var modelData
            objectName: "signal-node-detail"
            width: lane.width
            text: modelData.label + (modelData.synthDef ? " · " + modelData.synthDef : "")
            wrapMode: Text.WrapAnywhere
            color: Theme.accent
        }
    }
}
