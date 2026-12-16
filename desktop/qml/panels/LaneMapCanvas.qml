pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Shapes
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"
import "LaneMap.js" as LaneMap

// Surface de la carte (design system, Couloirs § 10) : la carte d'un couloir, ou une carte d'enchaînement
// qui pose plusieurs couloirs côte à côte. La surface n'a pas de taille imposée par la fenêtre : on la
// parcourt (barres de défilement, glisser du fond) et on la zoome. Le zoom est seulement optique ; le
// niveau de détail (« Complètes / Compactes ») se choisit dans l'en-tête et reste affiché.
Item {
    id: map
    required property var view
    property real zoom: 1
    readonly property alias menus: menus
    // « Ranger automatiquement » : colonnes et lignes sans limite de taille (LaneMap.arrangeLayout).
    function arrange(laneId) {
        const m = LaneMap.laneMap(view.lanes, laneId, view.mapOptions(laneId))
        if (!m) return
        view.arrangePlacements(laneId, LaneMap.arrangeLayout(m, metrics))
    }
    readonly property var metrics: ({
        nodeWidth: Theme.laneCardWidth, nodeHeight: Theme.laneCardHeight, nodeHeaderHeight: Theme.laneMapNodeHeaderHeight,
        spectrumFields: map.view.spectrumFields, fieldRowHeight: Theme.fontCaption + 2 * Theme.space1,
        pillWidth: Theme.laneMapPillWidth, pillHeight: Theme.laneMapPillHeight,
        outputWidth: Theme.laneMapPortalWidth, outputHeight: Theme.laneMapPortalHeight, ioGap: Theme.laneMapIoGap,
        nodeGap: Theme.laneCardGap, rowGap: Theme.laneMapRowGap, bandGap: Theme.laneMapBandGap,
        bandPadding: Theme.laneMapBandPadding, bandTabHeight: Theme.laneMapBandTabHeight,
        handleSpacing: Theme.laneMapHandleSpacing, handleInset: Theme.laneMapHandleInset,
        linkRadius: Theme.laneMapLinkRadius, linkStub: Theme.laneMapLinkStub, compact: map.view.compactCards
    })
    // Hors présentation Cartes, aucune carte n'est construite : ses objets ne doublent pas ceux des rangées.
    readonly property var laneIds: !view.mapMode ? [] : view.chain ? view.chain.lanes.filter(id => view.lanes.some(l => l.id === id))
                                              : view.currentLane && view.lanes.some(l => l.id === view.currentLane) ? [view.currentLane] : []
    readonly property bool framed: !!view.chain
    // Taille de chaque couloir, pour poser les cadres d'un enchaînement côte à côte par défaut.
    readonly property var sizes: laneIds.map(id => {
        const m = LaneMap.laneMap(view.lanes, id, view.mapOptions(id))
        const l = m ? LaneMap.mapLayout(m, metrics, view.placementsFor(id)) : {width: 0, height: 0}
        return {w: l.width + (framed ? 2 * Theme.laneMapGroupPadding : 0),
                h: l.height + (framed ? Theme.laneMapGroupHeaderHeight + 2 * Theme.laneMapGroupPadding : 0)}
    })
    property var liveFrames: ({})
    readonly property var frames: {
        const result = {}
        let x = 0
        laneIds.forEach((id, i) => {
            const saved = framed && view.chain ? view.chainFramesFor(view.chain.id)[id] : null
            const live = liveFrames[id]
            result[id] = live || (saved ? {x: saved.x, y: saved.y} : {x, y: 0})
            x += (sizes[i]?.w ?? 0) + Theme.laneMapSideGap
        })
        return result
    }
    readonly property real worldWidth: laneIds.reduce((w, id, i) => Math.max(w, (frames[id]?.x ?? 0) + (sizes[i]?.w ?? 0)), 0)
    readonly property real worldHeight: laneIds.reduce((h, id, i) => Math.max(h, (frames[id]?.y ?? 0) + (sizes[i]?.h ?? 0)), 0)
    readonly property int hiddenTotal: laneIds.reduce((n, id) => n + (LaneMap.laneMap(view.lanes, id, view.mapOptions(id))?.hiddenCount || 0), 0)
    objectName: "lane-map-canvas"
    clip: true
    // Enchaînement : un lien accent relie l'envoi d'un couloir à l'arrivée correspondante du suivant.
    property int built: 0
    readonly property var chainLinks: {
        if (!framed || built < 0) return []
        const result = []
        for (let i = 0; i + 1 < laneIds.length; i++) {
            const a = lanesRepeater.itemAt(i), b = lanesRepeater.itemAt(i + 1)
            const from = a?.nodeBox(laneIds[i] + "#to#" + laneIds[i + 1]), to = b?.nodeBox(laneIds[i + 1] + "#from#" + laneIds[i])
            if (!from || !to) continue
            result.push({id: laneIds[i] + "→" + laneIds[i + 1],
                         path: LaneMap.route({x: from.x + from.w, y: from.y + from.h / 2, side: "right"},
                                            {x: to.x, y: to.y + to.h / 2, side: "left"}, metrics, Theme.laneMapSideGap / 2)})
        }
        return result
    }

    // La molette zoome autour du pointeur. Les boutons gardent le coin haut-gauche de la vue : − puis +
    // ramène exactement la même vue (un point d'ancrage central serait rogné en bord de surface).
    function zoomAt(value, anchor) {
        const point = anchor || Qt.point(0, 0)
        const next = Math.max(Theme.laneMapZoomMin, Math.min(Theme.graphZoomMax, value))
        const worldX = (pan.contentX + point.x) / zoom, worldY = (pan.contentY + point.y) / zoom
        zoom = next
        pan.contentX = Math.max(0, worldX * next - point.x)
        pan.contentY = Math.max(0, worldY * next - point.y)
    }
    // « Ajuster » : réduit seulement si la carte ne tient pas, jamais au-delà de 100 %.
    function fit() {
        if (pan.width <= 0 || pan.height <= 0) return
        zoom = LaneMap.fitZoom(worldWidth + 2 * Theme.space4, worldHeight + 2 * Theme.space4, pan.width, pan.height, Theme.laneMapZoomMin, 1)
        pan.contentX = 0
        pan.contentY = 0
    }
    // Point d'insertion sous le pointeur pour un traitement glissé depuis la bibliothèque.
    function offerAt(offer, pointer, px, py) {
        const p = pointer.mapToItem(world, px, py)
        for (let i = 0; i < lanesRepeater.count; i++) {
            const hit = lanesRepeater.itemAt(i)?.offerAt(offer, p)
            if (hit) return hit
        }
        return null
    }
    function moveFrame(id, delta) {
        const base = frames[id]
        if (!map.frameOrigin[id]) map.frameOrigin = Object.assign({}, map.frameOrigin, {[id]: {x: base.x, y: base.y}})
        const o = map.frameOrigin[id]
        liveFrames = Object.assign({}, liveFrames, {[id]: {x: Math.max(0, o.x + delta.x / zoom), y: Math.max(0, o.y + delta.y / zoom)}})
    }
    property var frameOrigin: ({})
    function releaseFrame(id) {
        if (liveFrames[id] && view.chain) view.saveChainFrame(view.chain.id, id, liveFrames[id])
        const next = Object.assign({}, liveFrames), origins = Object.assign({}, frameOrigin)
        delete next[id]
        delete origins[id]
        liveFrames = next
        frameOrigin = origins
    }
    onLaneIdsChanged: {
        pan.contentX = 0
        pan.contentY = 0
    }

    // ---- En-tête de la carte : nom, compte, M / S, étapes cachées, détail, zoom ------------------------
    Rectangle {
        id: header
        objectName: "lane-map-header"
        width: parent.width
        height: Theme.toolbarHeight
        color: Theme.bgSurface
        border.color: Theme.borderStrong
        readonly property var lane: map.view.lanes.find(l => l.id === map.view.currentLane) ?? null
        TapHandler {
            acceptedButtons: Qt.RightButton
            enabled: !map.framed && !!header.lane
            onTapped: eventPoint => map.menus.openLane(header.lane.id, header, eventPoint.position)
        }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Theme.space3
            anchors.rightMargin: Theme.space2
            spacing: Theme.space2
            LaneKindBadge {
                visible: !map.framed && !!header.lane
                kind: header.lane?.kind ?? ""
            }
            Label {
                objectName: "lane-map-title"
                text: map.framed ? qsTr("Enchaînement") : header.lane?.name ?? qsTr("Aucun couloir")
                color: Theme.textStrong
                font.weight: Font.DemiBold
                font.pixelSize: Theme.fontCaption
            }
            Label {
                objectName: "lane-map-meta"
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                elide: Text.ElideRight
                text: map.framed ? map.laneIds.map(id => map.view.lanes.find(l => l.id === id)?.name).join(" → ")
                                 : header.lane ? map.view.laneMeta(header.lane.id) : ""
                color: Theme.textMuted
                font.family: Theme.fontMono
                font.pixelSize: Theme.fontMonoSmall
            }
            Toggle {
                objectName: "lane-map-mute"
                visible: !map.framed && header.lane?.canMute === true
                Layout.preferredWidth: Theme.laneMapGroupHeaderHeight - Theme.space2
                hint: qsTr("Muet")
                label: qsTr("M")
                Accessible.name: qsTr("Muet")
                checked: header.lane?.mute === true
                enabled: map.view.editable
                onColor: Theme.mute
                onToggled: on => map.view.monitor(map.view.rowOf(header.lane.id), {mute: on}, false)
            }
            Toggle {
                objectName: "lane-map-solo"
                visible: !map.framed && header.lane?.canSolo === true
                Layout.preferredWidth: Theme.laneMapGroupHeaderHeight - Theme.space2
                hint: qsTr("Solo")
                label: qsTr("S")
                Accessible.name: qsTr("Solo")
                checked: header.lane?.solo === true
                enabled: map.view.editable
                onToggled: on => map.view.monitor(map.view.rowOf(header.lane.id), {solo: on}, false)
            }
            // Rien ne disparaît sans trace (§ 10.4) : compte des étapes contournées cachées, « Afficher ».
            AbstractButton {
                id: hiddenPill
                objectName: "lane-map-hidden"
                visible: map.hiddenTotal > 0 || map.view.revealHidden
                Layout.preferredHeight: Theme.controlHeight - Theme.space1
                implicitWidth: hiddenRow.implicitWidth + 2 * Theme.space2
                Accessible.name: hiddenLabel.text + " · " + hiddenAction.text
                onClicked: map.view.revealHidden = !map.view.revealHidden
                background: Rectangle {
                    radius: height / 2
                    color: hiddenPill.hovered ? Theme.bgHover : "transparent"
                    border.color: Theme.bypass
                }
                contentItem: Row {
                    id: hiddenRow
                    spacing: Theme.space2
                    leftPadding: Theme.space2
                    Text {
                        id: hiddenLabel
                        anchors.verticalCenter: parent.verticalCenter
                        text: map.view.revealHidden ? qsTr("étapes contournées affichées") : qsTr("%1 contournées masquées").arg(map.hiddenTotal)
                        color: Theme.bypass
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.fontMonoTiny
                    }
                    Rectangle { width: 1; height: hiddenRow.height - Theme.space2; color: Theme.borderStrong; anchors.verticalCenter: parent.verticalCenter }
                    Text {
                        id: hiddenAction
                        anchors.verticalCenter: parent.verticalCenter
                        text: map.view.revealHidden ? qsTr("Cacher") : qsTr("Afficher")
                        color: Theme.textPrimary
                        font.pixelSize: Theme.fontSmall
                    }
                }
            }
            Item { Layout.fillWidth: true }
            Label {
                text: qsTr("Cartes")
                color: Theme.textMuted
                font.family: Theme.fontMono
                font.pixelSize: Theme.fontMonoTiny
            }
            SegmentedControl {
                objectName: "lane-map-detail"
                model: [qsTr("Complètes"), qsTr("Compactes")]
                segmentNames: ["lane-map-detail-full", "lane-map-detail-compact"]
                accessibleName: qsTr("Détail des cartes")
                currentIndex: map.view.compactCards ? 1 : 0
                onActivated: index => map.view.compactCards = index === 1
            }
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
        }
    }

    Item {
        id: surface
        anchors.top: header.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        clip: true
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
        LaneBackdrop {
            visible: !map.framed
            kind: header.lane?.kind ?? ""
        }
        Flickable {
            id: pan
            objectName: "lane-map-pan"
            anchors.fill: parent
            // Surface sans limite : au-delà du dernier bloc, de la place pour en déplacer un plus loin.
            // Le contenu ne rétrécit jamais sous la vue en cours : un réglage qui recalcule la carte ne recale
            // plus le défilement (image qui tremblait pendant le réglage d'un potentiomètre).
            contentWidth: Math.max(width + contentX, (map.worldWidth + 2 * Theme.space4 + Theme.laneMapSurfaceMargin) * map.zoom)
            contentHeight: Math.max(height + contentY, (map.worldHeight + 2 * Theme.space4 + Theme.laneMapSurfaceMargin) * map.zoom)
            boundsBehavior: Flickable.StopAtBounds
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
            ScrollBar.horizontal: Styled.ScrollBar {}
            ScrollBar.vertical: Styled.ScrollBar {}
            WheelHandler {
                target: null
                acceptedModifiers: Qt.ControlModifier
                onWheel: event => map.zoomAt(map.zoom * Math.pow(1.2, event.angleDelta.y / 120), pan.mapFromItem(null, point.scenePosition))
            }
            // Le fond : un clic efface la sélection, un clic droit ouvre le menu du fond, sauf si un bloc
            // a déjà traité ce clic (les gestionnaires du fond reçoivent aussi les clics sur les blocs).
            TapHandler { onTapped: Qt.callLater(() => { if (!map.menus.recent(map.view.lastPick)) map.view.clearSelection() }) }
            TapHandler {
                acceptedButtons: Qt.RightButton
                onTapped: eventPoint => map.menus.openBackground(pan, eventPoint.position)
            }
            Item {
                id: world
                objectName: "lane-map-world"
                x: Theme.space4 * map.zoom
                y: Theme.space4 * map.zoom
                width: map.worldWidth
                height: map.worldHeight
                scale: map.zoom
                transformOrigin: Item.TopLeft
                Repeater {
                    model: map.chainLinks
                    delegate: Shape {
                        id: chainLink
                        required property var modelData
                        objectName: "lane-chain-link-" + modelData.id
                        anchors.fill: parent
                        z: 1
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            strokeColor: Theme.accent
                            strokeWidth: Theme.laneMapLinkWidthSelected
                            fillColor: "transparent"
                            PathSvg { path: chainLink.modelData.path }
                        }
                    }
                }
                Repeater {
                    id: lanesRepeater
                    model: map.laneIds
                    onItemAdded: ++map.built
                    onItemRemoved: ++map.built
                    delegate: LaneMapLane {
                        required property string modelData
                        view: map.view
                        canvas: map
                        laneId: modelData
                        framed: map.framed
                        x: map.frames[modelData]?.x ?? 0
                        y: map.frames[modelData]?.y ?? 0
                        onFrameMoved: delta => map.moveFrame(modelData, delta)
                        onFrameReleased: map.releaseFrame(modelData)
                    }
                }
            }
        }
        Label {
            anchors.centerIn: parent
            visible: map.laneIds.length === 0
            text: map.view.lanes.length ? qsTr("Choisir un couloir dans la barre.") : qsTr("Aucun couloir.")
            color: Theme.textMuted
        }
        // Le premier clic droit est annoncé une fois par session (§ 10.6).
        HintBubble {
            objectName: "lane-map-hint"
            z: 2
            visible: !map.menus.seen && surface.width >= implicitWidth + 2 * Theme.space4
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.space4
            items: [{keys: [qsTr("Clic droit")], text: qsTr("actions sur l’élément")},
                    {keys: [qsTr("+")], text: qsTr("sur un lien pour insérer")},
                    {keys: [qsTr("Glisser")], text: qsTr("un bloc pour le placer")}]
        }
    }
    LaneMapMenus {
        id: menus
        view: map.view
        canvas: map
        property bool seen: false
        onUsed: seen = true
    }
}
