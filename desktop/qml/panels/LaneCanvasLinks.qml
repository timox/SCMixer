pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import SCMixer.Theme

Item {
    id: links
    required property var controller
    required property var viewport
    property var ownerRow: null
    width: viewport.width
    height: viewport.contentHeight
    function rootItem(owner) {
        const row=controller.rows.find(row => row.owner.id === owner)
        const index=controller.canvasRows.findIndex(root => root.owner.id === row?.root.id)
        return viewport.itemAtIndex(index)
    }
    function endpoint(ref) {
        return ownerRow ? ownerRow.port(ref.id,ref.side,links)
            : rootItem(ref.owner)?.findRow(ref.owner)?.port(ref.id,ref.side,links) || null
    }
    function bounds(ref) {
        return ownerRow ? {x:0,y:0,width,height} : rootItem(ref.owner)?.wireBounds(links) || {x:0,y:0,width,height}
    }

    function hit(pointer,x,y) {
        const p = pointer.mapToItem(links,x,y)
        for (let i=0;i<edges.count;i++) {
            const edge = edges.itemAt(i)
            if (edge?.allowed && edge.ends && Math.hypot(p.x-edge.center.x,p.y-edge.center.y) <= edge.slotSize / 2)
                return {owner:edge.modelData.owner,after:edge.modelData.after}
        }
        return null
    }
    Repeater {
        id: edges
        model: links.controller.canvasConnections.filter(edge => links.ownerRow ? !edge.structural && edge.owner === links.ownerRow.row.owner.id : edge.structural)
        delegate: Item {
            id: edge
            required property var modelData
            width: links.width
            height: links.height
            readonly property var ends: {
                if (!links?.controller || !links?.viewport) return null
                const revision = links.controller.wireRevision
                const w = links.viewport.width, h = links.viewport.contentHeight, scroll = links.viewport.contentY
                const from = links.endpoint(modelData.from), to = links.endpoint(modelData.to)
                return from && to ? {from,to,bounds:links.bounds(modelData.from)} : null
            }
            readonly property var center: ends ? {x:(ends.from.x+ends.to.x)/2,y:(ends.from.y+ends.to.y)/2} : {x:0,y:0}
            readonly property bool allowed: !modelData.structural && links.controller.acceptsConnection(modelData)
            readonly property bool highlighted: allowed && links.controller.dropHint?.owner === modelData.owner && links.controller.dropHint?.after === modelData.after
            readonly property real slotSize: Theme.controlHeight
            readonly property var owner: links.controller.rows.find(row => row.owner.id === modelData.owner)
            readonly property bool verticalFrom: modelData.from.side === "branch-out" || (owner?.depth > 0 && modelData.from.id === "#entry")
            readonly property bool verticalTo: modelData.to.side === "branch-in" || (owner?.depth > 0 && modelData.to.id === "#exit")
            readonly property var fromRow: links.controller.rows.find(row => row.owner.id === modelData.from.owner)
            readonly property bool bypassed: fromRow?.steps.find(step => step.id === modelData.from.id)?.bypass === true
            readonly property color ink: bypassed ? Theme.bypass : owner?.role ? Theme[owner.role] : Theme.sigAudio
            readonly property real spanX: ends ? Math.max(Theme.laneCardGap,Math.abs(ends.to.x-ends.from.x)/2) : 0
            readonly property real spanY: ends ? Math.max(Theme.laneCardGap/2,Math.abs(ends.to.y-ends.from.y)/2) : 0
            function boundX(x) { return ends ? Math.max(ends.bounds.x,Math.min(ends.bounds.x+ends.bounds.width,x)) : 0 }
            function boundY(y) { return ends ? Math.max(ends.bounds.y,Math.min(ends.bounds.y+ends.bounds.height,y)) : 0 }
            Shape {
                anchors.fill: parent
                visible: !!edge.ends
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: edge.highlighted ? Theme.accent : edge.ink
                    strokeWidth: edge.highlighted ? 3 : 2
                    strokeStyle: edge.bypassed ? ShapePath.DashLine : ShapePath.SolidLine
                    dashPattern: [2,2]
                    fillColor: "transparent"
                    startX: edge.ends?.from.x || 0
                    startY: edge.ends?.from.y || 0
                    PathCubic {
                        x: edge.ends?.to.x || 0
                        y: edge.ends?.to.y || 0
                        control1X: edge.ends ? edge.boundX(edge.ends.from.x+(edge.verticalFrom ? 0 : edge.spanX)) : 0
                        control1Y: edge.ends ? edge.boundY(edge.ends.from.y+(edge.verticalFrom ? edge.spanY : 0)) : 0
                        control2X: edge.ends ? edge.boundX(edge.ends.to.x-(edge.verticalTo ? 0 : edge.spanX)) : 0
                        control2Y: edge.ends ? edge.boundY(edge.ends.to.y-(edge.verticalTo ? edge.spanY : 0)) : 0
                    }
                }
                ShapePath {
                    strokeColor: edge.ink
                    strokeWidth: 2
                    fillColor: "transparent"
                    startX: (edge.ends?.to.x || 0) - (edge.verticalTo ? Theme.space1 : Theme.space2)
                    startY: (edge.ends?.to.y || 0) - (edge.verticalTo ? Theme.space2 : Theme.space1)
                    PathLine { x: edge.ends?.to.x || 0; y: edge.ends?.to.y || 0 }
                    PathLine { x:(edge.ends?.to.x || 0) + (edge.verticalTo ? Theme.space1 : -Theme.space2); y:(edge.ends?.to.y || 0) + (edge.verticalTo ? -Theme.space2 : Theme.space1) }
                }
            }
            Rectangle {
                parent: links.parent
                z: 3
                objectName: "lane-slot-" + edge.modelData.owner + "-" + (edge.modelData.after ?? "entry")
                x: edge.center.x - width/2
                y: edge.center.y - height/2
                width: edge.slotSize
                height: width
                radius: width/2
                visible: edge.allowed && !!edge.ends
                color: edge.highlighted ? Theme.accent : Theme.bgRaised
                border.color: Theme.accent
                border.width: 2
                Text {
                    anchors.centerIn: parent
                    text: "+"
                    color: edge.highlighted ? Theme.onAccent : Theme.textStrong
                    font.pixelSize: Theme.fontTitle
                }
            }
        }
    }
}
