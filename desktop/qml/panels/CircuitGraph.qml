pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Shapes
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"
import "CircuitObjects.js" as Objects
import "LaneMap.js" as LaneMap

Item {
    id: graph
    required property var circuit
    property string selectedId: ""
    property var selectedAnchor: null
    property bool editable: false
    property var placements: ({})
    property real zoom: 1
    property bool autoFit: true
    signal picked(string id)
    signal insertionRequested(var endpoint, point position)
    signal contextRequested(string objectId, point position)
    readonly property int margin: Theme.space6 + Theme.laneMapLinkStub
    readonly property var geometry: {
        const document = circuit
        const objects = Objects.objects(document)
        const rows = Objects.layoutRows(document)
        const sizes = objects.map(o => ({
            w:Theme.laneCardWidth,
            h:Math.max(Theme.laneMapPortalHeight + Theme.space3,
                (Math.max(Objects.graphPorts(document,o,true).length,Objects.graphPorts(document,o,false).length)+1) * Theme.laneMapHandleSpacing)
        }))
        const coordinates = LaneMap.sessionLayout(rows,sizes,Theme.laneMapSideGap,placements,Theme.laneMapTrackSpacing)
        const shiftY = Math.max(0,-Math.min(0,...Object.values(coordinates).map(p=>p.y)))
        const frames = objects.map((o,i) => ({
            id:o.id,object:o,x:coordinates[o.id].x+margin,y:coordinates[o.id].y+margin+shiftY,w:sizes[i].w,h:sizes[i].h
        }))
        const edges = LaneMap.sessionLinks(Objects.graphEdges(document,frames),frames,{
            linkStub:Theme.laneMapLinkStub,linkRadius:Theme.laneMapLinkRadius,trackSpacing:Theme.laneMapTrackSpacing
        })
        return {objects,frames,edges,shiftY}
    }
    readonly property string objectKey: JSON.stringify(geometry.objects.map(o => o.id))
    readonly property var objectIds: JSON.parse(objectKey)
    readonly property var frames: geometry.frames
    readonly property var edges: geometry.edges
    readonly property real shiftY: geometry.shiftY
    readonly property bool complete: edges.length === (circuit?.processingGraph.connections.length ?? 0)
    readonly property real worldWidth: Math.max(0,...frames.map(f=>f.x+f.w))+margin
    readonly property real worldHeight: Math.max(0,...frames.map(f=>f.y+f.h))+margin
    readonly property real fit: LaneMap.fitZoom(worldWidth,worldHeight,pan.width,pan.height,Theme.laneMapZoomMin,1)
    readonly property real effectiveZoom: autoFit ? fit : zoom
    function selectPort(ref, item, position) {
        if (editable && complete && Objects.insertionAnchor(circuit,ref) >= 0)
            insertionRequested(ref,item.mapToItem(graph,position.x,position.y))
    }
    function selectedPort(ref) {
        return selectedAnchor?.objectId === ref.objectId && selectedAnchor?.portId === ref.portId
    }
    function moveFrame(id,x,y) {
        placements = Object.assign({},placements,{[id]:{x:Math.max(0,x-margin),y:y-margin-shiftY}})
    }
    function zoomBy(factor) {
        zoom = Math.min(2,Math.max(Theme.laneMapZoomMin,effectiveZoom*factor))
        autoFit = false
    }
    ColumnLayout {
        anchors.fill: parent
        RowLayout {
            Layout.fillWidth: true
            Label {
                Layout.fillWidth: true
                text: graph.complete ? qsTr("ProcessingGraph · %1 connexions").arg(graph.edges.length) : qsTr("Erreur : port de connexion absent du modèle")
                color: graph.complete ? Theme.textStrong : Theme.warn
                elide: Text.ElideRight
            }
            ActionButton { text: "−"; onClicked: graph.zoomBy(0.8) }
            Label { text: Math.round(graph.effectiveZoom*100)+"%"; color:Theme.textSecondary; font.family:Theme.fontMono }
            ActionButton { text: "+"; onClicked: graph.zoomBy(1.25) }
            ActionButton {
                text: qsTr("Ajuster")
                onClicked: graph.autoFit = true
            }
            ActionButton {
                text: qsTr("Ranger")
                onClicked: { graph.placements = {}; graph.autoFit = true }
            }
        }
        Flickable {
            id: pan
            objectName: "object-graph"
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: Math.max(width,graph.worldWidth*graph.effectiveZoom)
            contentHeight: Math.max(height,graph.worldHeight*graph.effectiveZoom)
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.horizontal: ScrollBar {}
            ScrollBar.vertical: ScrollBar {}
            Item {
                id: sheet
                width: graph.worldWidth
                height: graph.worldHeight
                scale: graph.effectiveZoom
                transformOrigin: Item.TopLeft
                Repeater {
                    model: graph.edges
                    delegate: Item {
                        id: wire
                        required property var modelData
                        readonly property var source: modelData.connection.source
                        readonly property bool canInsert: graph.editable && graph.complete &&
                            ["series","sum","route"].includes(modelData.connection.operation) &&
                            Objects.insertionAnchor(graph.circuit,source) >= 0
                        anchors.fill: sheet
                        Shape {
                            anchors.fill: parent
                            preferredRendererType: Shape.CurveRenderer
                            ShapePath {
                                strokeColor: wire.modelData.connection.operation === "wetDry" ? Theme.warn
                                    : wire.modelData.connection.operation === "sidechain" ? Theme.catPlugin
                                    : Theme.sigAudio
                                strokeWidth: graph.selectedPort(wire.source) ? Theme.laneMapLinkWidthSelected : Theme.laneMapLinkWidth
                                strokeStyle: wire.modelData.connection.operation === "wetDry" ? ShapePath.DashLine : ShapePath.SolidLine
                                fillColor: "transparent"
                                PathSvg { path: wire.modelData.path }
                            }
                        }
                        ActionButton {
                            id: insertButton
                            visible: wire.canInsert
                            objectName: "object-graph-insert-" + wire.modelData.id
                            text: "+"
                            size: "small"
                            highlighted: graph.selectedPort(wire.source)
                            width: Theme.subtleHeight
                            height: width
                            x: wire.modelData.mid.x - width/2
                            y: wire.modelData.mid.y - height/2
                            onClicked: graph.selectPort(wire.source,insertButton,Qt.point(insertButton.width/2,insertButton.height/2))
                            TapHandler { acceptedButtons: Qt.RightButton; onTapped: eventPoint => graph.selectPort(wire.source,insertButton,eventPoint.position) }
                            Styled.ToolTip.visible: hovered
                            Styled.ToolTip.text: qsTr("Insérer après %1").arg(Objects.endpoint(graph.circuit,wire.source).label)
                        }
                    }
                }
                Repeater {
                    model: graph.objectIds
                    delegate: Rectangle {
                        id: card
                        required property string modelData
                        readonly property var frame: graph.frames.find(f=>f.id===modelData)
                        readonly property var object: frame?.object
                        readonly property bool selected: graph.selectedId === object?.id
                        readonly property var inputs: Objects.graphPorts(graph.circuit,object,false)
                        readonly property var outputs: Objects.graphPorts(graph.circuit,object,true)
                        x: frame?.x ?? 0
                        y: frame?.y ?? 0
                        width: frame?.w ?? 0
                        height: frame?.h ?? 0
                        color: Theme.bgSurface
                        radius: Theme.radiusSmall
                        border.width: selected ? Theme.focusRingWidth : 1
                        border.color: selected ? Theme.accent : object?.bypass ? Theme.bypass : Theme.borderStrong
                        objectName: "object-graph-node-" + (object?.id || "")
                        Column {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: card.object?.splitter || card.object?.sum ? Theme.space1 : (parent.height-height)/2
                            width: parent.width - Theme.space4
                            spacing: Theme.space1
                            Label {
                                width: parent.width
                                text: Objects.name(graph.circuit,card.object)
                                color: Theme.textStrong
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                                horizontalAlignment: Text.AlignHCenter
                            }
                            Label {
                                width: parent.width
                                visible: !card.object?.splitter && !card.object?.sum
                                text: card.object?.bypass ? qsTr("Contourné")
                                    : card.object?.definition ? qsTr("Instance") : qsTr("Routage")
                                color: Theme.textSecondary
                                font.pixelSize: Theme.fontCaption
                                elide: Text.ElideRight
                                horizontalAlignment: Text.AlignHCenter
                            }
                        }
                        TapHandler { onTapped: graph.picked(card.object.id) }
                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.RightButton
                            enabled: graph.editable && graph.complete
                            onClicked: mouse => graph.contextRequested(card.object.id,card.mapToItem(graph,mouse.x,mouse.y))
                        }
                        DragHandler {
                            id: handle
                            target: null
                            property real startX: 0
                            property real startY: 0
                            onActiveChanged: {
                                if (active) {
                                    startX = card.x
                                    startY = card.y
                                    graph.zoom = graph.effectiveZoom
                                    graph.autoFit = false
                                    graph.picked(card.object.id)
                                }
                            }
                            onActiveTranslationChanged: if (active)
                                graph.moveFrame(card.object.id,startX+activeTranslation.x,startY+activeTranslation.y)
                        }
                        Repeater {
                            model: card.inputs
                            delegate: Rectangle {
                                required property var modelData
                                required property int index
                                width: Theme.laneMapPortSize
                                height: width
                                radius: width/2
                                x: -width/2
                                y: card.height * (index+1)/(card.inputs.length+1)-height/2
                                color: modelData.optional ? Theme.textMuted : Theme.sigAudio
                                Label {
                                    visible: !!card.object?.sum
                                    anchors.left: parent.right
                                    anchors.leftMargin: Theme.space1
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: Objects.portLabel(graph.circuit,card.object,modelData.id)
                                    font.pixelSize: Theme.fontCaption
                                    color: Theme.textSecondary
                                }
                                HoverHandler { id: hovering }
                                Styled.ToolTip.visible: hovering.hovered
                                Styled.ToolTip.text: Objects.portLabel(graph.circuit,card.object,modelData.id) + " · " + (modelData.valueType || (modelData.channels + " ch"))
                            }
                        }
                        Repeater {
                            model: card.outputs
                            delegate: Rectangle {
                                id: port
                                required property var modelData
                                required property int index
                                readonly property var reference: ({objectId:card.object.id,portId:modelData.id})
                                width: Theme.laneMapHandleSize
                                height: width
                                radius: width/2
                                x: card.width - width/2
                                y: card.height * (index+1)/(card.outputs.length+1)-height/2
                                color: graph.selectedPort(reference) ? Theme.accent : modelData.optional ? Theme.textMuted : Theme.sigAudio
                                border.color: Theme.bgCanvas
                                border.width: Theme.focusRingWidth
                                Label {
                                    visible: !!card.object?.splitter
                                    anchors.right: parent.left
                                    anchors.rightMargin: Theme.space1
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: Objects.portLabel(graph.circuit,card.object,port.modelData.id)
                                    font.pixelSize: Theme.fontCaption
                                    color: Theme.textSecondary
                                }
                                HoverHandler { id: portHover }
                                TapHandler { onTapped: eventPoint => graph.selectPort(port.reference,port,eventPoint.position) }
                                MouseArea {
                                    anchors.fill: parent
                                    acceptedButtons: Qt.RightButton
                                    enabled: graph.editable && graph.complete && Objects.insertionAnchor(graph.circuit,port.reference) >= 0
                                    onClicked: mouse => graph.selectPort(port.reference,port,Qt.point(mouse.x,mouse.y))
                                }
                                Styled.ToolTip.visible: portHover.hovered
                                Styled.ToolTip.text: Objects.portLabel(graph.circuit,card.object,modelData.id) + " · " + (modelData.valueType || (modelData.channels + " ch"))
                            }
                        }
                    }
                }
            }
        }
    }
}
