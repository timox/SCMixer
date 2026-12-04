pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Shapes
import SCMixer.Style as Styled
import SCMixer.Theme
import "GraphLayout.js" as GraphLayout
import "GraphNavigation.js" as Navigation

Flickable {
    id: view
    property var snapshot: ({})
    property string selectedId: ""
    property int detailLevel: 1
    property var folded: ({})
    property var activity: ({})
    property bool circuitsActive: false
    property real zoom: 1
    signal picked(string id)
    signal foldRequested(string id)
    readonly property var nav: Navigation.index(snapshot)
    FontMetrics { id: caption; font.family:Theme.fontFamily; font.pixelSize: Theme.fontCaption }
    FontMetrics { id: mono; font.family:Theme.fontMono; font.pixelSize:Theme.fontCaption }
    readonly property var metrics: ({
        padding:Math.round(Theme.graphFramePadding*zoom), rowGap:Math.round(Theme.graphRowGap*zoom),
        railGap:Math.round(Theme.graphRailGap*zoom), badge:Theme.graphBadgeSizeSmall,
        nodeWidth:Math.round(Theme.graphNodeWidth*zoom), nodeHeight:Math.max(
            detailLevel === 2 ? Math.ceil(2*mono.height+Theme.graphControlGap) : caption.height+Theme.graphFramePadding,
            Math.round(Theme.graphNodeHeight*zoom)),
        detailWidth:Math.round(Theme.graphDetailWidth*zoom), titleWidth:Theme.graphGroupTitleWidth,
        viewportWidth:view.width,
        groupIdWidth:g=>caption.advanceWidth(qsTr("Groupe #%1").arg(g.nodeId)),
        nodePortsWidth:n=>caption.advanceWidth(view.shortPorts(n)),
        nodeTitleWidth:n=>caption.advanceWidth(nav.byId.get(n.id).label),
        nodeDetailWidth:n=>Math.max(caption.advanceWidth(nav.byId.get(n.id).label),
            ...view.detailLines(n).map(line=>mono.advanceWidth(line))),
        groupTextWidth:g=>caption.advanceWidth(nav.byId.get(g.id).label),
        busTextWidth:b=>caption.advanceWidth(b.hardwareOutput ? qsTr("Sortie %1").arg(Navigation.range(b)) : Navigation.range(b)),
        rangeTextWidth:b=>caption.advanceWidth(Navigation.range(b).split(" · ")[0]),
        countTextWidth:n=>caption.advanceWidth(qsTr("%1 nœuds, replié").arg(n))
    })
    readonly property var diagram: GraphLayout.project(snapshot,detailLevel,folded,metrics)
    readonly property var selected: nav.byId.get(selectedId)
    readonly property var trail: Navigation.path(nav, selectedId)
    readonly property var nearGroup: trail.filter(e => e.category === "group").pop()
    readonly property var endpoints: selected?.category === "bus"
        ? new Set(selected.item.writers.concat(selected.item.readers)) : new Set()
    readonly property var visibleKinds: [...new Set(diagram.tiles.map(t=>nav.byId.get(t.id).kind)
        .concat(diagram.frames.some(f=>!f.root) ? ["group"] : [], diagram.labels.length ? ["bus"] : []))]
    readonly property bool hasLane: !!paths.lane
    property string hoverBus: ""
    property Item focusedControl: null
    readonly property var paths: {
        const path = {normal:"",returnPath:"",silent:"",unknown:"",sound:"",accent:"",lane:""}
        for (const stroke of diagram.strokes) {
            const pickedBus = stroke.bus === selectedId
            if (stroke.branch || pickedBus || stroke.bus === hoverBus) path.lane += stroke.path
            if (pickedBus || stroke.bus === hoverBus) path.accent += stroke.path
            let key = "normal"
            if (circuitsActive) {
                const state = activity[stroke.writer]
                key = state === true ? "sound" : state === false ? "silent" : "unknown"
            } else if (stroke.role === "return" || stroke.role === "feedback") key = "returnPath"
            path[key] += stroke.path
        }
        return path
    }
    function busAt(x,y) {
        const tolerance=Theme.graphPinSize/2
        let hit="", distance=tolerance
        for (const stroke of diagram.strokes) {
            const p=stroke.points
            for (let i=1;i<p.length;i++) {
                const a=p[i-1], b=p[i]
                const dx=x-Math.max(Math.min(a[0],b[0]), Math.min(x, Math.max(a[0],b[0])))
                const dy=y-Math.max(Math.min(a[1],b[1]), Math.min(y, Math.max(a[1],b[1])))
                const d=Math.hypot(dx,dy)
                if (d<distance) { hit=stroke.bus; distance=d }
            }
        }
        return hit
    }
    function ports(items) { return (items || []).map(Navigation.range).join(", ") || "—" }
    function shortPorts(node) {
        function ranges(ports) { return (ports || []).map(Navigation.channelRange).join(", ") || "—" }
        return "⇥ " + ranges(node.reads) + "   ⇤ " + ranges(node.writes)
    }
    function detailLines(node) {
        return ["#" + node.nodeId + " " + node.synthDef, "⇥ " + ports(node.reads), "⇤ " + ports(node.writes)]
    }
    function revealSelection() {
        if (!width || !height) return
        const id=selectedId
        const tile=diagram.tiles.find(t=>t.id===id)
        const rect=tile || diagram.labels.find(l=>l.bus.id===id)
                || diagram.frames.find(f=>f.id===id)
        if (!rect) return
        const margin=Theme.graphFramePadding
        const rw=rect.w || rect.width || Theme.graphNodeWidth, rh=rect.h || Theme.graphNodeHeight
        const owner=diagram.frames.find(f=>f.id===(tile?.parent || rect.owner))
        function position(offset, start, extent, parentStart, viewport, total) {
            const end = start + Math.min(viewport,extent) + margin
            const first = parentStart !== undefined && end - parentStart + margin <= viewport ? parentStart : start
            return Math.max(0, Math.min(total-viewport,first-margin,Math.max(offset,end-viewport)))
        }
        contentX=position(contentX,rect.x,rw,owner?.x,width,contentWidth)
        contentY=position(contentY,rect.y,rh,owner?.y,height,contentHeight)
    }
    onSelectedIdChanged: Qt.callLater(revealSelection)
    onWidthChanged: Qt.callLater(revealSelection)
    onHeightChanged: Qt.callLater(revealSelection)
    function zoomAt(value, anchor) {
        const rx=(contentX+anchor.x)/contentWidth, ry=(contentY+anchor.y)/contentHeight
        zoom=Math.min(Theme.graphZoomMax, Math.max(Theme.graphZoomMin,value))
        contentX=Math.max(0, Math.min(contentWidth-width, rx*contentWidth-anchor.x))
        contentY=Math.max(0, Math.min(contentHeight-height, ry*contentHeight-anchor.y))
    }
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    contentWidth: Math.max(width, diagram.width)
    contentHeight: Math.max(height, diagram.height)
    ScrollBar.horizontal: Styled.ScrollBar {}
    ScrollBar.vertical: Styled.ScrollBar {}
    WheelHandler {
        acceptedModifiers: Qt.ControlModifier
        target: null
        onWheel: event => {
            const anchor=view.mapFromItem(null,point.scenePosition)
            view.zoomAt(view.zoom * Math.pow(targetScaleMultiplier,event.angleDelta.y / 120),anchor)
            event.accepted=true
        }
    }
    PinchHandler {
        target: null
        property real initialZoom: 1
        onActiveChanged: if (active) initialZoom=view.zoom
        onScaleChanged: if (active) view.zoomAt(initialZoom*activeScale,view.mapFromItem(null,centroid.scenePosition))
    }

    Rectangle {
        id: sheet
        width: view.contentWidth; height: view.contentHeight
        color: Theme.surfaceDeep
        Repeater {
            model: view.diagram.frames
            delegate: Rectangle {
                required property var modelData
                objectName: "route-zone-" + modelData.id
                z: 1; x: modelData.x; y: modelData.y; width: modelData.w; height: modelData.h
                radius: Theme.radiusLg
                color: Navigation.zone(view.nav.byId.get(modelData.id),view.trail,Theme)
            }
        }
        Shape {
            z: 1; anchors.fill: parent; preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: Theme.busLane; fillColor: "transparent"
                strokeWidth: Theme.graphFramePadding
                PathSvg { path: view.paths.lane }
            }
        }
        Repeater {
            model: view.diagram.frames
            delegate: Shape {
                id: frame
                required property var modelData
                objectName: "route-frame-" + modelData.id
                z: 2; visible: !modelData.root
                x:modelData.x; y:modelData.y; width:modelData.w; height:modelData.h
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    readonly property bool closest: view.nearGroup?.item.id === frame.modelData.id
                    strokeColor: closest ? Theme.accent : Theme.line; fillColor: "transparent"
                    strokeWidth: closest ? Theme.graphFocusStroke : Theme.graphFrameStroke
                    PathRectangle { width:frame.width; height:frame.height; radius: Theme.radiusLg }
                }
            }
        }
        GraphRails { objectName: "route-signal-rails"; z: view.circuitsActive ? 4 : 3; anchors.fill: parent; paths: view.paths }
        Shape {
            objectName: "route-selection-outline"
            z: view.circuitsActive ? 3 : 4; anchors.fill: parent; preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: Theme.accent; strokeWidth: view.circuitsActive ? Theme.graphStrokeActive + Theme.graphStroke : Theme.graphStrokeActive; fillColor: "transparent"
                PathSvg { path: view.paths.accent }
            }
        }
        MouseArea {
            z: 4; anchors.fill: parent
            hoverEnabled: true
            onPositionChanged: event=> { view.hoverBus=view.busAt(event.x,event.y) }
            onExited: view.hoverBus=""
            onClicked: event=> { const id=view.busAt(event.x,event.y); if (id) view.picked(id) }
        }
        Repeater {
            model:view.diagram.frames.filter(f=>f.summaryCard)
            delegate: Rectangle {
                required property var modelData
                z:5; x:modelData.x+border.width; y:modelData.y+border.width
                width:modelData.w-border.width*2; height:modelData.h-border.width*2; radius:Theme.radiusLg
                border.width:Theme.graphFrameStroke; border.color:Theme.controlBorder
                color:Theme.surfacePanel
                Rectangle {
                    anchors.fill:parent; radius:parent.radius
                    color:Navigation.zone(view.nav.byId.get(modelData.id),view.trail,Theme)
                }
            }
        }
        Repeater {
            model: view.diagram.tiles
            delegate: Rectangle {
                id: tile
                required property var modelData
                objectName: "route-tile-" + modelData.id
                z: 5; x:modelData.x; y:modelData.y; width:modelData.w; height:modelData.h
                color: Theme.surfacePanel; radius: Theme.radiusMd
                border.width: chosen ? Theme.graphFocusStroke : (modelData.compact ? 0 : Theme.graphFrameStroke)
                border.color: chosen ? Theme.accent : Theme.controlBorder
                readonly property bool chosen: view.selectedId===modelData.id || view.endpoints.has(modelData.id)
                Rectangle {
                    anchors.fill: parent; anchors.margins:tile.border.width
                    radius:tile.radius; color:Theme.selectionZone4; visible:tile.modelData.id===view.selectedId
                }
            }
        }
        Repeater {
            model: view.diagram.tiles
            delegate: GraphMapControl {
                id: tileButton
                required property var modelData
                objectName: "route-port-" + modelData.id
                readonly property var entry: view.nav.byId.get(modelData.id)
                readonly property bool detailed: view.detailLevel===2 && !modelData.compact
                readonly property var processingActive: modelData.node.hints?.processingActive
                readonly property var signalPresent: view.circuitsActive ? view.activity[modelData.id] : undefined
                readonly property string signalLabel: !view.circuitsActive ? "" : signalPresent === true ? qsTr("Signal détecté")
                    : signalPresent === false ? qsTr("Silence mesuré") : qsTr("Non mesuré")
                readonly property string portsText: qsTr("Bus lus : %1\nBus écrits : %2").arg(view.ports(modelData.node.reads)).arg(view.ports(modelData.node.writes))
                z:6; x:modelData.x; y:modelData.y; width:modelData.w; height:modelData.h
                kind:entry.kind; iconOnly:modelData.compact; badgeSize:iconOnly ? Theme.graphBadgeSizeSmall : Theme.graphBadgeSize
                prominent:!!modelData.readerCard || signalPresent === true
                leftPadding: iconOnly ? 0 : Theme.radiusSm
                rightPadding:leftPadding
                ink: signalPresent === true ? Theme.stateOk : Theme.textPrimary; text:entry.label
                detail:modelData.readerCard ? view.shortPorts(modelData.node)
                    : detailed ? view.detailLines(modelData.node).join("\n") : ""
                opacity: processingActive === false ? Theme.graphInactiveOpacity : 1
                tooltip:entry.label + (processingActive === true ? qsTr(" · Actif") : processingActive === false ? qsTr(" · Inactif") : "")
                    + (signalLabel ? "\n" + signalLabel : "")
                    +"\n#"+modelData.node.nodeId+" "+modelData.node.synthDef+"\n"+portsText
                Rectangle {
                    objectName: "route-active-" + tileButton.modelData.id
                    visible: tileButton.processingActive === true
                    anchors.top:parent.top; anchors.right:parent.right
                    anchors.margins:tileButton.iconOnly ? 0 : Theme.radiusSm
                    width:tileButton.iconOnly ? Theme.graphControlGap : Theme.graphPinSize
                    height:width; radius:width/2; color:Theme.stateOk
                }
                Rectangle {
                    objectName: "route-signal-" + tileButton.modelData.id
                    visible: tileButton.signalPresent === true
                    anchors.bottom: parent.bottom
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: tileButton.width - tileButton.leftPadding - tileButton.rightPadding
                    height: Theme.graphStrokeActive
                    color: Theme.stateOk
                }
                onClicked:view.picked(modelData.id)
                onActiveFocusChanged: if (activeFocus) view.focusedControl=this
            }
        }
        Repeater {
            model:view.diagram.frames
            delegate: Item {
                id: title
                required property var modelData
                visible: !modelData.root
                z:6; x:modelData.x+Theme.graphFramePadding/2; y:modelData.y
                width:modelData.w-Theme.graphFramePadding; height:view.metrics.badge+view.metrics.padding
                AbstractButton {
                    id: expander
                    objectName:"route-fold-"+title.modelData.id
                    width:Theme.graphBadgeSize; height:Math.min(title.height,title.modelData.h)
                    padding:0; text:title.modelData.folded ? "▸" : "▾"
                    Accessible.name:qsTr("Replier ou déplier %1").arg(view.nav.byId.get(title.modelData.id).label)
                    background:null
                    contentItem:Text { text:expander.text; font.pixelSize:Theme.fontCaption; color:Theme.textSecondary; verticalAlignment:Text.AlignVCenter }
                    onClicked:view.foldRequested(title.modelData.id)
                    onActiveFocusChanged: if (activeFocus) view.focusedControl=this
                }
                GraphMapControl {
                    objectName:"route-group-"+title.modelData.id
                    x:expander.width; height:title.height; width:title.modelData.titleWidth-x-Theme.graphFramePadding/2
                    kind:title.modelData.summaryCard ? title.modelData.role : "group"
                    prominent:title.modelData.summaryCard
                    badgeSize:title.modelData.summaryCard ? Theme.graphBadgeSize : Theme.graphBadgeSizeSmall
                    ink:title.modelData.summaryCard ? Theme.textPrimary : Theme.textSecondary
                    text:(title.modelData.summaryCard && title.modelData.group.hints?.label) || view.nav.byId.get(title.modelData.id).label
                    tooltip:view.nav.byId.get(title.modelData.id).label
                    onClicked:view.picked(title.modelData.id)
                    onActiveFocusChanged: if (activeFocus) view.focusedControl=this
                }
                Text {
                    visible:title.modelData.summaryCard; x:Theme.graphFramePadding/2; y:title.height
                    height:title.height; verticalAlignment:Text.AlignVCenter
                    color:Theme.textSecondary; font.family:Theme.fontFamily; font.pixelSize:Theme.fontCaption
                    text:qsTr("Groupe #%1").arg(title.modelData.group.nodeId)
                }
                Text {
                    visible:title.modelData.folded || !title.modelData.count && !title.modelData.group.children.length
                    x:title.modelData.folded ? title.modelData.countX-title.x : Theme.graphFramePadding
                    y:title.modelData.countY !== undefined ? title.modelData.countY-title.y
                      : title.modelData.summaryCard ? title.height*2 - (title.height-Theme.graphBadgeSizeSmall)/2
                      : title.modelData.folded ? 0 : title.height
                    height:title.height; verticalAlignment:Text.AlignVCenter
                    font.pixelSize:Theme.fontCaption; color:Theme.textSecondary
                    text:title.modelData.count ? qsTr("%1 nœuds, replié").arg(title.modelData.count) : qsTr("vide")
                }
            }
        }
        Repeater {
            model:view.diagram.labels
            delegate: GraphMapControl {
                id: busLabel
                required property var modelData
                objectName:"route-bus-"+modelData.bus.id
                z:6; x:modelData.x; y:modelData.y; width:modelData.width; height:view.metrics.badge+view.metrics.padding
                kind:"bus"; ink:Theme.nodeBus; centerContents:!!modelData.vertical
                readonly property bool highlighted: view.selectedId===modelData.bus.id || view.hoverBus===modelData.bus.id
                background: Rectangle {
                    visible:busLabel.highlighted; radius:Theme.radiusMd
                    color:Theme.surfaceRaised; border.color:Theme.accent
                }
                text:modelData.bus.hardwareOutput ? qsTr("Sortie %1").arg(Navigation.range(modelData.bus))
                     : modelData.vertical ? Navigation.range(modelData.bus).split(" · ")[0] : Navigation.range(modelData.bus)
                detail:modelData.bus.hints?.created ? qsTr("Bus créé") : ""
                tooltip:qsTr("Bus %1").arg(Navigation.range(modelData.bus))
                onHoveredChanged:{ if (hovered) view.hoverBus=modelData.bus.id; else if (view.hoverBus===modelData.bus.id) view.hoverBus="" }
                onClicked:view.picked(modelData.bus.id)
                onActiveFocusChanged: if (activeFocus) view.focusedControl=this
            }
        }
        Repeater {
            model:view.diagram.pins
            delegate:Rectangle {
                required property var modelData
                z:6; width:Theme.graphPinSize; height:width; radius:width/2
                x:modelData.x-width/2; y:modelData.y-height/2
                color:view.selectedId===modelData.bus || view.hoverBus===modelData.bus ? Theme.accent : Theme.textSecondary
                border.width:Theme.graphStroke; border.color:Theme.surfaceDeep
            }
        }
        Rectangle {
            z:7; visible:!!view.focusedControl?.visualFocus
            readonly property point pos:view.focusedControl?.mapToItem(sheet,0,0) || Qt.point(0,0)
            x:pos.x; y:pos.y; width:view.focusedControl?.width || 0; height:view.focusedControl?.height || 0
            color:"transparent"; border.width:Theme.graphStroke; border.color:Theme.focusRing; radius:Theme.radiusMd
        }
    }
}
