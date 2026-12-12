pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Shapes
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"
import "LaneMap.js" as LaneMap

// Canevas de la carte des couloirs (design system, Couloirs § 9) : on le déplace et on le zoome ; il porte
// les groupes (LaneMapGroup), les envois du groupe désigné, le zoom en bas à gauche et la mini-carte en
// bas à droite. Disposition calculée par LaneMap.js à partir du modèle tenu par LaneView.
Item {
    id: map
    required property var view
    property real zoom: 1
    property string hovered: ""
    readonly property bool compact: zoom < Theme.laneMapZoomHeaders
    readonly property bool folded: zoom < Theme.laneMapZoomCollapsed
    readonly property var metrics: ({
        nodeWidth: Theme.laneCardWidth, nodeHeight: Theme.laneCardHeight, nodeHeaderHeight: Theme.laneMapNodeHeaderHeight,
        pillWidth: Theme.laneMapPillWidth, pillHeight: Theme.laneMapPillHeight,
        outputWidth: Theme.laneMapOutputWidth, outputHeight: Theme.laneMapOutputHeight,
        nodeGap: Theme.laneCardGap, rowGap: Theme.laneMapRowGap, bandGap: Theme.laneMapBandGap,
        bandPadding: Theme.laneMapBandPadding, bandTabHeight: Theme.laneMapBandTabHeight,
        handleSpacing: Theme.laneMapHandleSpacing, handleInset: Theme.laneMapHandleInset,
        linkRadius: Theme.laneMapLinkRadius, linkStub: Theme.laneMapLinkStub,
        groupWidth: Theme.laneMapGroupWidth, groupGap: Theme.laneMapGroupGap, columnGap: Theme.laneMapColumnGap,
        sideGap: Theme.laneMapSideGap, groupHeaderHeight: Theme.laneMapGroupHeaderHeight, miniHeight: Theme.laneMapMiniHeight,
        miniPerRow: Theme.laneMapMiniPerRow, groupPadding: Theme.laneMapGroupPadding, summaryHeight: Theme.laneMapSummaryHeight,
        maxColumns: Theme.laneMapMaxColumns, viewWidth: Math.max(1, pan.width / map.zoom - 2 * Theme.space4),
        viewHeight: Math.max(1, pan.height / map.zoom - 2 * Theme.space4), compact: map.compact, collapseAll: map.folded
    })
    readonly property var layout: LaneMap.layoutMap(view.mapModel, {
        expanded: view.expandedGroups, selected: view.selectedRoot,
        visible: group => LaneMap.matches(group, view.mapFilter, view.mapQuery)
    }, metrics)
    readonly property string focusGroup: hovered || view.selectedRoot
    readonly property var sends: LaneMap.sendLinks(view.mapModel, layout, focusGroup, metrics)
    objectName: "lane-map-canvas"
    clip: true

    function zoomAt(value, anchor) {
        const point = anchor || Qt.point(pan.width / 2, pan.height / 2)
        const next = Math.max(Theme.laneMapZoomMin, Math.min(Theme.graphZoomMax, value))
        const worldX = (pan.contentX + point.x) / zoom, worldY = (pan.contentY + point.y) / zoom
        zoom = next
        pan.contentX = Math.max(0, worldX * next - point.x)
        pan.contentY = Math.max(0, worldY * next - point.y)
    }
    // La disposition dépend du zoom (colonnes à la largeur visible) : mesurer d'abord à 100 %.
    function fit() {
        if (pan.width <= 0 || pan.height <= 0) return
        zoom = 1
        zoom = LaneMap.fitZoom(layout.width + 2 * Theme.space4, layout.height + 2 * Theme.space4, pan.width, pan.height,
                               Theme.laneMapZoomMin, 1)
        pan.contentX = 0
        pan.contentY = 0
    }
    // Amène un groupe à l'écran (ouverture depuis la mini-chaîne, la recherche ou la liste).
    function reveal(id) {
        const box = layout.boxes[id]
        if (!box) return
        pan.contentX = Math.max(0, Math.min(pan.contentWidth - pan.width, (box.x + Theme.space4) * zoom - Theme.space4))
        pan.contentY = Math.max(0, Math.min(pan.contentHeight - pan.height, (box.y + Theme.space4) * zoom - Theme.space4))
    }

    Rectangle { anchors.fill: parent; color: Theme.bgCanvas }
    Canvas {
        id: grid
        anchors.fill: parent
        readonly property real step: Theme.gridStep * map.zoom
        readonly property real offsetX: -pan.contentX % step
        readonly property real offsetY: -pan.contentY % step
        onStepChanged: requestPaint()
        onOffsetXChanged: requestPaint()
        onOffsetYChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            ctx.fillStyle = Theme.gridDot
            for (let x = offsetX + step / 2; x < width; x += step)
                for (let y = offsetY + step / 2; y < height; y += step)
                    ctx.fillRect(x, y, 1, 1)
        }
    }

    Flickable {
        id: pan
        objectName: "lane-map-pan"
        anchors.fill: parent
        contentWidth: Math.max(width, (map.layout.width + 2 * Theme.space4) * map.zoom)
        contentHeight: Math.max(height, (map.layout.height + 2 * Theme.space4) * map.zoom)
        boundsBehavior: Flickable.StopAtBounds
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
        ScrollBar.horizontal: Styled.ScrollBar {}
        ScrollBar.vertical: Styled.ScrollBar {}
        WheelHandler {
            target: null
            acceptedModifiers: Qt.ControlModifier
            onWheel: event => map.zoomAt(map.zoom * Math.pow(1.2, event.angleDelta.y / 120), pan.mapFromItem(null, point.scenePosition))
        }
        TapHandler { onTapped: map.view.clearSelection() }

        Item {
            id: world
            objectName: "lane-map-world"
            x: Theme.space4 * map.zoom
            y: Theme.space4 * map.zoom
            width: map.layout.width
            height: map.layout.height
            scale: map.zoom
            transformOrigin: Item.TopLeft

            // Envois du groupe sélectionné ou survolé (§ 9.4), sous les groupes.
            Repeater {
                model: map.sends
                delegate: Shape {
                    id: send
                    required property var modelData
                    objectName: "lane-send-" + modelData.id
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeColor: Theme.accent
                        strokeWidth: Theme.laneMapLinkWidthSelected
                        strokeStyle: send.modelData.mute ? ShapePath.DashLine : ShapePath.SolidLine
                        dashPattern: [3, 3]
                        fillColor: "transparent"
                        PathSvg { path: send.modelData.path }
                    }
                }
            }
            Repeater {
                model: Object.keys(map.layout.boxes)
                delegate: LaneMapGroup {
                    required property string modelData
                    view: map.view
                    map: map
                    groupId: modelData
                }
            }
            // Sorties physiques des sorties et des bus (maquette CarteCouloirsEnsemble).
            Rectangle {
                objectName: "lane-map-physical"
                visible: !!map.layout.physical
                x: map.layout.physical?.x ?? 0
                y: map.layout.physical?.y ?? 0
                width: map.layout.physical?.w ?? 0
                height: map.layout.physical?.h ?? 0
                radius: Theme.radiusCard
                color: Theme.bgPanel
                border.color: Theme.borderStrong
                Column {
                    x: Theme.laneMapGroupPadding
                    width: parent.width - 2 * Theme.laneMapGroupPadding
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.space1
                    Text {
                        text: qsTr("Sorties physiques")
                        color: Theme.textStrong
                        font.weight: Font.DemiBold
                        font.pixelSize: Theme.fontCaption
                    }
                    Text {
                        width: parent.width
                        elide: Text.ElideRight
                        text: (map.layout.physical?.lanes || []).map(id => map.view.mapModel.groups[id].name + " → "
                                  + map.view.destinationsText(map.view.mapModel.groups[id].physical)).join(" · ")
                        color: Theme.textMuted
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.fontMonoTiny
                    }
                }
            }
            // Groupes repliés qui ne tiennent pas dans la colonne de gauche.
            Rectangle {
                objectName: "lane-map-summary"
                visible: !!map.layout.summary
                x: map.layout.summary?.x ?? 0
                y: map.layout.summary?.y ?? 0
                width: map.layout.summary?.w ?? 0
                height: map.layout.summary?.h ?? 0
                radius: Theme.radiusCard
                color: Theme.bgPanel
                border.color: Theme.borderStrong
                Text {
                    anchors.centerIn: parent
                    text: qsTr("+ %1 couloirs repliés").arg(map.layout.summary?.count ?? 0)
                    color: Theme.textMuted
                    font.family: Theme.fontMono
                    font.pixelSize: Theme.fontMonoSmall
                }
                TapHandler { onTapped: map.view.collapseAll() }
            }
        }
    }

    Label {
        anchors.centerIn: parent
        visible: map.view.mapModel.order.length > 0 && Object.keys(map.layout.boxes).length === 0
        text: qsTr("Aucun couloir ne correspond au filtre.")
        color: Theme.textMuted
    }

    // Zoom, en bas à gauche : −, valeur, +, « Ajuster », « Tout replier ».
    Rectangle {
        id: zoomBar
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.margins: Theme.space3
        width: zoomRow.implicitWidth + 2 * Theme.space1
        height: zoomRow.implicitHeight + 2 * Theme.space1
        radius: Theme.radiusCard
        color: Theme.bgPanel
        border.color: Theme.borderStrong
        RowLayout {
            id: zoomRow
            anchors.centerIn: parent
            spacing: Theme.space1
            ActionButton {
                objectName: "lane-map-zoom-out"
                text: "−"
                Accessible.name: qsTr("Réduire le zoom de la carte")
                enabled: map.zoom > Theme.laneMapZoomMin
                onClicked: map.zoomAt(map.zoom / 1.2)
            }
            ActionButton {
                objectName: "lane-map-zoom-reset"
                text: Math.round(map.zoom * 100) + " %"
                Accessible.name: qsTr("Rétablir le zoom à 100 %")
                font.family: Theme.fontMono
                onClicked: map.zoomAt(1)
            }
            ActionButton {
                objectName: "lane-map-zoom-in"
                text: "+"
                Accessible.name: qsTr("Agrandir la carte")
                enabled: map.zoom < Theme.graphZoomMax
                onClicked: map.zoomAt(map.zoom * 1.2)
            }
            ActionButton {
                objectName: "lane-map-fit"
                text: qsTr("Ajuster")
                onClicked: map.fit()
            }
            ActionButton {
                objectName: "lane-map-collapse-all"
                text: qsTr("Tout replier")
                enabled: Object.keys(map.view.expandedGroups).length > 0
                onClicked: map.view.collapseAll()
            }
        }
    }

    // Mini-carte, en bas à droite : groupes et cadre de la fenêtre ; un clic y déplace la vue.
    Rectangle {
        id: miniMap
        objectName: "lane-map-minimap"
        readonly property real ratio: Math.min((width - 2 * Theme.space1) / Math.max(1, map.layout.width),
                                               (height - 2 * Theme.space1) / Math.max(1, map.layout.height))
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Theme.space3
        width: Theme.laneMapMiniMapWidth
        height: Theme.laneMapMiniMapHeight
        radius: Theme.radiusCard
        color: Theme.bgPanel
        border.color: Theme.borderStrong
        visible: map.width > 3 * width
        Accessible.role: Accessible.Graphic
        Accessible.name: qsTr("Mini-carte des couloirs")
        Repeater {
            model: Object.keys(map.layout.boxes)
            delegate: Rectangle {
                required property string modelData
                readonly property var box: map.layout.boxes[modelData]
                x: Theme.space1 + box.x * miniMap.ratio
                y: Theme.space1 + box.y * miniMap.ratio
                width: Math.max(1, box.w * miniMap.ratio)
                height: Math.max(1, box.h * miniMap.ratio)
                radius: Theme.radiusHair
                color: modelData === map.focusGroup ? Theme.accentFaint : Theme.borderStrong
                border.color: modelData === map.focusGroup ? Theme.accent : "transparent"
            }
        }
        Rectangle {
            objectName: "lane-map-minimap-viewport"
            x: Theme.space1 + Math.max(0, pan.contentX / map.zoom - Theme.space4) * miniMap.ratio
            y: Theme.space1 + Math.max(0, pan.contentY / map.zoom - Theme.space4) * miniMap.ratio
            width: Math.min(miniMap.width - x, pan.width / map.zoom * miniMap.ratio)
            height: Math.min(miniMap.height - y, pan.height / map.zoom * miniMap.ratio)
            color: "transparent"
            border.color: Theme.accent
            border.width: 1
        }
        MouseArea {
            anchors.fill: parent
            onPressed: mouse => move(mouse)
            onPositionChanged: mouse => move(mouse)
            function move(mouse) {
                const wx = (mouse.x - Theme.space1) / miniMap.ratio, wy = (mouse.y - Theme.space1) / miniMap.ratio
                pan.contentX = Math.max(0, Math.min(pan.contentWidth - pan.width, (wx + Theme.space4) * map.zoom - pan.width / 2))
                pan.contentY = Math.max(0, Math.min(pan.contentHeight - pan.height, (wy + Theme.space4) * map.zoom - pan.height / 2))
            }
        }
    }
}
