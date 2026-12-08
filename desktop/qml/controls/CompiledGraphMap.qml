pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Shapes
import SCMixer.Theme
import "CompiledGraphLayout.js" as Graph

Flickable {
    id: view
    required property var document
    required property var stage
    property var stageLabels: ({})
    required property bool stageOnly
    required property int selectedId
    signal picked(int id)
    property real zoom: 1
    property bool automaticZoom: true
    readonly property var plan: Graph.layout(document, stage, stageOnly, zoom, {
        minWidth: Theme.cellWidthDense, portWidth: Theme.cellWidthDense / 2, charWidth: labelMetric.advanceWidth,
        cardHeight: Theme.listRowHeight, layerGap: Theme.graphRowGap * 2, gap: Theme.graphFramePadding,
        margin: Theme.listGroupHeight
    })
    TextMetrics { id: labelMetric; font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal; text: "M" }
    readonly property var visibleRates: [...new Set(plan.edges.map(e => e.rate))]
    function ink(rate) {
        return ({ar:Theme.controlBorder, kr:Theme.catStage, ir:Theme.textSecondary, dr:Theme.warn})[rate] || Theme.borderStrong
    }
    function dash(rate) { return ({kr:[4,3], ir:[1,3], dr:[8,4]})[rate] || [1,1] }
    function zoomAt(value, x, y) {
        automaticZoom = false
        const rx = (contentX + x) / Math.max(1, contentWidth), ry = (contentY + y) / Math.max(1, contentHeight)
        zoom = Math.min(Theme.graphZoomMax, Math.max(Theme.graphZoomMin, value))
        contentX = Math.max(0, Math.min(contentWidth - width, rx * contentWidth - x))
        contentY = Math.max(0, Math.min(contentHeight - height, ry * contentHeight - y))
    }
    function reveal(id) {
        const node = plan.nodes.find(n => n.id === id)
        if (!node) return
        const x = drawing.x + node.x, y = node.y
        if (x < contentX || x + node.width > contentX + width)
            contentX = Math.max(0, Math.min(contentWidth - width, x - (width - node.width) / 2))
        if (y < contentY || y + node.height > contentY + height)
            contentY = Math.max(0, Math.min(contentHeight - height, y - (height - node.height) / 2))
    }
    function fitStage() {
        automaticZoom = true
        if (!width || !height || !plan.width || !plan.height) return
        zoom = Math.max(1, Math.min(Theme.graphZoomMax, width * zoom / plan.width, height * zoom / plan.height))
        contentX = 0
        contentY = 0
    }
    onDocumentChanged: Qt.callLater(fitStage)
    onStageOnlyChanged: Qt.callLater(fitStage)
    onWidthChanged: if (automaticZoom) Qt.callLater(fitStage)
    onHeightChanged: if (automaticZoom) Qt.callLater(fitStage)
    clip: true
    layer.enabled: true
    boundsBehavior: Flickable.StopAtBounds
    contentWidth: Math.max(width, plan.width)
    contentHeight: Math.max(height, plan.height)
    ScrollBar.horizontal: ScrollBar {}
    ScrollBar.vertical: ScrollBar {}
    WheelHandler {
        acceptedModifiers: Qt.ControlModifier
        target: null
        onWheel: event => {
            const p = view.mapFromItem(null, point.scenePosition)
            view.zoomAt(view.zoom * Math.pow(targetScaleMultiplier, event.angleDelta.y / 120), p.x, p.y)
            event.accepted = true
        }
    }
    PinchHandler {
        target: null
        property real initial: 1
        onActiveChanged: if (active) initial = view.zoom
        onScaleChanged: if (active) {
            const p = view.mapFromItem(null, centroid.scenePosition)
            view.zoomAt(initial * activeScale, p.x, p.y)
        }
    }
    Item {
        id: drawing
        x: (view.contentWidth - width) / 2
        width: view.plan.width
        height: view.plan.height
        Repeater {
            model: view.plan.zones
            delegate: Rectangle {
                required property var modelData
                x: modelData.x; y: modelData.y; width: modelData.width; height: modelData.height
                color: Theme.selectionZone2; border.color: Theme.borderStrong; radius: Theme.radiusControl
                Text { text: view.stageLabels[parent.modelData.stage] || parent.modelData.stage; x: Theme.graphControlGap; color: Theme.textSecondary; font.pixelSize: Theme.fontCaption }
            }
        }
        Repeater {
            model: view.plan.edges
            delegate: Shape {
                id: edge
                required property var modelData
                objectName: "ugen-edge-" + modelData.from + "-" + modelData.to + "-" + modelData.slot
                readonly property bool highlighted: modelData.from === view.selectedId || modelData.to === view.selectedId
                opacity: view.selectedId < 0 || highlighted ? 1 : 0.5
                z: highlighted ? 1 : 0
                x: Math.min(modelData.x1, modelData.x2) - Theme.graphControlGap
                y: modelData.y1
                width: Math.abs(modelData.x1 - modelData.x2) + 2 * Theme.graphControlGap
                height: modelData.y2 - modelData.y1
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    fillColor: "transparent"; strokeColor: view.ink(edge.modelData.rate)
                    strokeWidth: edge.highlighted ? Theme.graphStroke : Theme.graphFocusStroke
                    strokeStyle: edge.modelData.rate === "ar" ? ShapePath.SolidLine : ShapePath.DashLine
                    dashPattern: view.dash(edge.modelData.rate)
                    startX: edge.modelData.x1 - edge.x; startY: 0
                    PathCubic {
                        x: edge.modelData.x2 - edge.x; y: edge.height
                        control1X: edge.modelData.x1 - edge.x; control1Y: edge.height / 2
                        control2X: x; control2Y: edge.height / 2
                    }
                }
                ShapePath {
                    strokeWidth: 0; fillColor: view.ink(edge.modelData.rate)
                    startX: edge.modelData.x2 - edge.x; startY: edge.height
                    PathLine { relativeX: -Theme.graphControlGap; relativeY: -Theme.graphSectionGap }
                    PathLine { relativeX: Theme.graphSectionGap; relativeY: 0 }
                    PathLine { x: edge.modelData.x2 - edge.x; y: edge.height }
                }
            }
        }
        Repeater {
            model: view.plan.nodes
            delegate: ItemDelegate {
                id: card
                z: 2
                required property var modelData
                x: modelData.x; y: modelData.y; width: modelData.width; height: modelData.height
                objectName: "ugen-node-" + modelData.id
                readonly property bool control: modelData.controls.length > 0
                readonly property bool chosen: view.selectedId === modelData.id
                readonly property string controlsText: modelData.controls.map(c => c.name + " : " + c.default).join(" · ")
                Accessible.name: control ? controlsText : modelData.label + " · " + modelData.rate
                ToolTip.visible: hovered || visualFocus
                ToolTip.text: Accessible.name + (control ? "\n" + modelData.controls.map(c => c.setting?.label || c.setting?.field || "").filter(Boolean).join(" · ") : "")
                padding: 0
                background: Item {
                    Rectangle {
                        anchors.fill: parent; visible: !card.control
                        color: card.modelData.inStage ? Theme.bgRaised : Theme.bgSurface
                        border.color: card.chosen || card.visualFocus ? Theme.accent : card.modelData.inStage ? view.ink(card.modelData.rate) : Theme.borderStrong
                        border.width: card.chosen || card.visualFocus ? Theme.graphStroke : Theme.graphFrameStroke
                        radius: Theme.radiusSmall
                    }
                    Shape {
                        visible: card.control; anchors.fill: parent
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            strokeWidth: card.chosen ? Theme.graphStroke : Theme.graphFrameStroke
                            strokeColor: card.chosen || card.visualFocus ? Theme.accent : Theme.controlBorder
                            fillColor: Theme.bgRaised
                            startX: Theme.graphSectionGap; startY: 0
                            PathLine { x: card.width - Theme.graphSectionGap; y: 0 }
                            PathLine { x: card.width; y: card.height }
                            PathLine { x: 0; y: card.height }
                            PathLine { x: Theme.graphSectionGap; y: 0 }
                        }
                    }
                }
                contentItem: Item {
                    Row {
                        width: parent.width; height: card.height / 3
                        Repeater {
                            model: card.modelData.inputs
                            delegate: Rectangle {
                                required property var modelData
                                width: card.width / Math.max(1, card.modelData.inputs.length); height: card.height / 3
                                color: "transparent"; border.color: Theme.borderStrong
                                Text {
                                    anchors.fill: parent; elide: Text.ElideRight; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                                    text: modelData.node === undefined ? String(modelData.value) : modelData.argument || ""
                                    visible: modelData.node === undefined || view.zoom >= 0.85
                                    color: modelData.node === undefined ? Theme.codeNumber : Theme.textSecondary
                                    font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoSmall
                                }
                            }
                        }
                    }
                    Text {
                        anchors.centerIn: parent; width: parent.width - Theme.graphSectionGap
                        horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                        text: card.control ? card.controlsText : card.modelData.label + "  " + card.modelData.rate
                        font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal * view.zoom
                        color: card.chosen || card.modelData.inStage ? Theme.textStrong : Theme.textSecondary
                    }
                    Repeater {
                        model: card.modelData.outputs
                        delegate: Rectangle {
                            required property int index
                            x: (index + 0.5) * card.width / card.modelData.outputs - width / 2
                            y: card.height - height / 2
                            width: Theme.graphPinSize; height: width; radius: width / 2
                            color: view.ink(card.modelData.rate)
                        }
                    }
                }
                onClicked: view.picked(modelData.id)
                onActiveFocusChanged: if (activeFocus) view.reveal(modelData.id)
            }
        }
    }
}
