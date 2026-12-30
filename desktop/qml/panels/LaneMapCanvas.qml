pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Shapes
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"
import "LaneMap.js" as LaneMap

// Une seule surface. Le cadrage reste indépendant des envois et du niveau de détail.
Item {
    id: map
    required property var view
    property real zoom: 1
    readonly property alias menus: menus
    // Revenir au placement calculé, sans figer les positions courantes.
    function arrange(laneId) { view.resetPlacements(laneId) }
    function arrangeAll() {
        view.arrangeAll()
        fit()
    }
    readonly property var metrics: ({
        nodeWidth: Theme.laneCardWidth, nodeHeight: Theme.laneCardHeight, nodeHeaderHeight: Theme.laneMapNodeHeaderHeight,
        spectrumFields: map.view.spectrumFields, fieldRowHeight: Theme.fontCaption + 2 * Theme.space1,
        pillWidth: Theme.laneMapPillWidth, pillHeight: Theme.laneMapPillHeight,
        outputWidth: Theme.laneMapPortalWidth, outputHeight: Theme.laneMapPortalHeight, ioGap: Theme.laneMapIoGap,
        nodeGap: Theme.laneCardGap, rowGap: Theme.laneMapRowGap, bandGap: Theme.laneMapBandGap,
        bandPadding: Theme.laneMapBandPadding, bandTabHeight: Theme.laneMapBandTabHeight,
        handleSpacing: Theme.laneMapHandleSpacing, handleInset: Theme.laneMapHandleInset,
        linkRadius: Theme.laneMapLinkRadius, linkStub: Theme.laneMapLinkStub, compact: map.view.compactCards,
        barWidth: Theme.laneMapBarWidth, trackSpacing: Theme.laneMapTrackSpacing
    })
    // Une mise à jour des réglages ne doit pas recréer les délégués ni interrompre un glisser.
    readonly property string laneKey: JSON.stringify(view.displayedLanes)
    readonly property var laneIds: JSON.parse(laneKey)
    readonly property var sizes: laneIds.map(id => {
        const m = LaneMap.laneMap(view.lanes, id, view.mapOptions(id))
        const l = m ? LaneMap.mapLayout(m, metrics, view.placementsFor(id)) : {width: 0, height: 0}
        const saved = liveSizes[id] || view.sessionFrames[id] || {}
        return {w: Math.max(l.width + 2 * Theme.laneMapGroupPadding, saved.w || 0),
                h: Math.max(l.height + Theme.laneMapGroupHeaderHeight + 2 * Theme.laneMapGroupPadding, saved.h || 0)}
    })
    property var liveFrames: ({})
    property var liveSizes: ({})
    readonly property var layoutFrames: LaneMap.sessionLayout(view.listedLanes, sizes, Theme.laneMapSideGap, view.sessionFrames, Theme.laneMapTrackSpacing)
    readonly property var frames: Object.assign({}, layoutFrames, liveFrames)
    readonly property real worldWidth: laneIds.reduce((w, id, i) => Math.max(w, (frames[id]?.x ?? 0) + (sizes[i]?.w ?? 0)), 0)
    readonly property real worldHeight: laneIds.reduce((h, id, i) => Math.max(h, (frames[id]?.y ?? 0) + (sizes[i]?.h ?? 0)), 0)
    // Un cadre posé au-dessus ou à gauche de l'origine étend la carte ; les autres positions ne changent pas.
    readonly property real worldLeft: laneIds.reduce((x, id) => Math.min(x, frames[id]?.x ?? 0), 0)
    readonly property real worldTop: laneIds.reduce((y, id) => Math.min(y, frames[id]?.y ?? 0), 0)
    readonly property int hiddenTotal: laneIds.reduce((n, id) => n + (LaneMap.laneMap(view.lanes, id, view.mapOptions(id))?.hiddenCount || 0), 0)
    objectName: "lane-map-canvas"
    clip: true
    property int built: 0
    property Item hoveredEnd: null
    property Item focusedEnd: null
    readonly property string highlightedSend: (hoveredEnd || focusedEnd)?.sendId ?? ""
    // Lien d'une carte mis en évidence : celui dont le menu est ouvert, sinon celui dont le point d'insertion est
    // survolé. Les autres liens sont atténués.
    property string hoveredLink: ""
    readonly property string selectedLink: menus.linkMenu.visible ? (menus.link?.key ?? "") : hoveredLink
    function frameSpot(item) {
        if (zoom * item.width >= 24) return
        const center = item.mapToItem(world, item.width/2, item.height/2)
        pan.cancelFlick()
        automatic = false
        zoom = 1
        pan.contentX = center.x
        pan.contentY = center.y
    }
    readonly property var chainLinks: {
        if (built < 0) return []
        const result = [], rects = []
        const index = new Map(laneIds.map((id, i) => [id, i]))
        for (const lane of view.listedLanes) {
            if (!index.has(lane.id)) continue
            const a = lanesRepeater.itemAt(index.get(lane.id))
            for (const d of lane.destinations || []) {
                if (d.kind !== "lane" || !index.has(d.laneId)) continue
                const b = lanesRepeater.itemAt(index.get(d.laneId))
                const from = a?.nodeBox(lane.id + "#to#" + d.laneId)
                const to = b?.nodeBox(d.laneId + "#from#" + lane.id)
                if (!from || !to) continue
                result.push({source: lane.id, target: d.laneId, id: lane.id + "→" + d.laneId, mute: !!lane.mute || !!d.mute,
                    from: {x: from.x + from.w, y: from.y + from.h / 2}, to: {x: to.x, y: to.y + to.h / 2}})
            }
            if (a) rects.push({x: a.x, y: a.y, w: a.width, h: a.height})
        }
        // Une piste par lien ; un lien qui traverserait un autre couloir passe entre les cadres.
        return LaneMap.sessionLinks(result, rects, metrics)
    }

    readonly property real sessionZoom: pan.width > 0 && pan.height > 0
        ? LaneMap.fitZoom(worldWidth - worldLeft + 2 * Theme.space4, worldHeight - worldTop + 2 * Theme.space4, pan.width, pan.height, 0, 1) : 1
    property string focusId: ""
    property bool lensOn: false
    readonly property bool canMagnify: GraphicsInfo.api !== GraphicsInfo.Software
    readonly property string activeLane: lensHover.hovered && lens.hoverIndex >= 0 ? laneIds[lens.hoverIndex] : view.currentLane
    function actualSize() {
        const f = frames[view.currentLane], box = sizes[laneIds.indexOf(view.currentLane)]
        if (!f || !box) { zoomAt(1); return }
        pan.cancelFlick()
        automatic = false
        zoom = 1
        pan.contentX = f.x + box.w / 2
        pan.contentY = f.y + box.h / 2
    }
    Styled.Dialog {
        id: confirmArrange
        objectName: "confirm-arrange"
        anchors.centerIn: Overlay.overlay
        title: qsTr("Ranger toute la carte ?")
        modal: true
        Label {
            text: qsTr("Les positions, les tailles et les points d’attache manuels seront réinitialisés.")
            width: 340
            wrapMode: Text.Wrap
            color: Theme.textPrimary
        }
        footer: Styled.DialogButtonBox {
            ActionButton { text: qsTr("Annuler"); DialogButtonBox.buttonRole: DialogButtonBox.RejectRole }
            ActionButton { text: qsTr("Ranger"); DialogButtonBox.buttonRole: DialogButtonBox.AcceptRole }
        }
        onAccepted: map.arrangeAll()
    }
    property bool automatic: true
    function zoomAt(value, anchor) {
        if (value <= sessionZoom && (sessionZoom < 1 || zoom > 1) && value < zoom) { fit(); return }
        automatic = false
        const point = anchor || Qt.point(pan.width / 2, pan.height / 2)
        const next = Math.max(Math.min(sessionZoom, Theme.laneMapZoomMin), Math.min(Theme.graphZoomMax, value))
        const dx = point.x - pan.width / 2, dy = point.y - pan.height / 2
        const x = (pan.contentX + dx) / zoom, y = (pan.contentY + dy) / zoom
        zoom = next
        pan.contentX = Math.max(worldLeft * next, Math.min(worldWidth * next, x * next - dx))
        pan.contentY = Math.max(worldTop * next, Math.min(worldHeight * next, y * next - dy))
    }
    function reframe() {
        if (!automatic || pan.width <= 0 || pan.height <= 0 || !laneIds.length) return
        const i = laneIds.indexOf(focusId)
        const box = sizes[i], origin = frames[focusId]
        if (i < 0 || !box || !origin) {
            focusId = ""
            zoom = sessionZoom
            pan.contentX = (worldLeft + worldWidth) * zoom / 2
            pan.contentY = (worldTop + worldHeight) * zoom / 2
            return
        }
        zoom = LaneMap.fitZoom(box.w + 2 * Theme.space4, box.h + 2 * Theme.space4, pan.width, pan.height, 0, 1)
        pan.contentX = (origin.x + box.w / 2) * zoom
        pan.contentY = (origin.y + box.h / 2) * zoom
    }
    function focusLane(id) {
        pan.cancelFlick()
        focusId = id
        automatic = true
        reframe()
    }
    function fit() { focusLane("") }
    onLaneKeyChanged: {
        if (focusId && !laneIds.includes(focusId)) automatic = true
        Qt.callLater(reframe)
    }
    onWorldWidthChanged: Qt.callLater(reframe)
    onWorldHeightChanged: Qt.callLater(reframe)
    onWorldLeftChanged: Qt.callLater(reframe)
    onWorldTopChanged: Qt.callLater(reframe)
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
        automatic = false
        const base = frames[id]
        if (!map.frameOrigin[id]) map.frameOrigin = Object.assign({}, map.frameOrigin, {[id]: {x: base.x, y: base.y}})
        const o = map.frameOrigin[id]
        liveFrames = Object.assign({}, liveFrames, {[id]: {x: o.x + delta.x / zoom, y: o.y + delta.y / zoom}})
    }
    property var frameOrigin: ({})
    function releaseFrame(id) {
        if (liveFrames[id]) view.saveFrame(id, liveFrames[id])
        const next = Object.assign({}, liveFrames), origins = Object.assign({}, frameOrigin)
        delete next[id]
        delete origins[id]
        liveFrames = next
        frameOrigin = origins
    }
    function stretchFrame(id, size) {
        automatic = false
        liveSizes = Object.assign({}, liveSizes, {[id]: size})
    }
    function releaseSize(id) {
        if (liveSizes[id]) view.resizeFrame(id, liveSizes[id])
        const next = Object.assign({}, liveSizes)
        delete next[id]
        liveSizes = next
    }
    // Les outils partagent la barre du couloir quand sa largeur le permet.
    Rectangle {
        id: header
        objectName: "lane-map-header"
        readonly property bool inlineTools: !!map.view.toolsHost?.inlineTools
        parent: inlineTools ? map.view.toolsHost : map
        width: parent.width
        readonly property bool compact: width < 910
        readonly property bool tiny: width < 370
        height: inlineTools ? parent.height : Theme.toolbarHeight
        color: inlineTools ? "transparent" : Theme.bgSurface
        border.color: inlineTools ? "transparent" : Theme.borderStrong
        readonly property var lane: map.view.lanes.find(l => l.id === map.view.currentLane) ?? null
        TapHandler {
            acceptedButtons: Qt.RightButton
            enabled: !!header.lane
            onTapped: eventPoint => map.menus.openLane(header.lane.id, header, eventPoint.position)
        }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Theme.space3
            anchors.rightMargin: Theme.space2
            spacing: header.tiny ? 2 : Theme.space2
            LaneMonitor { visible: !header.compact; view: map.view; lane: header.lane }
            // Rien ne disparaît sans trace (§ 10.4) : compte des étapes contournées cachées, « Afficher ».
            AbstractButton {
                id: hiddenPill
                objectName: "lane-map-hidden"
                visible: (map.hiddenTotal > 0 || map.view.revealHidden) && header.width >= 530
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
                        text: map.view.revealHidden ? qsTr("Visibles") : qsTr("%1 masqués").arg(map.hiddenTotal)
                        color: Theme.bypass
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.fontMonoTiny
                    }
                    Rectangle { visible: hiddenAction.visible; width: 1; height: hiddenRow.height - Theme.space2; color: Theme.borderStrong; anchors.verticalCenter: parent.verticalCenter }
                    Text {
                        id: hiddenAction
                        visible: header.width >= 1130
                        anchors.verticalCenter: parent.verticalCenter
                        text: map.view.revealHidden ? qsTr("Masquer les contournés") : qsTr("Afficher les contournés")
                        color: Theme.textPrimary
                        font.pixelSize: Theme.fontSmall
                    }
                }
            }
            Item { Layout.fillWidth: true }
            Label {
                visible: header.width >= 1200
                text: qsTr("Cartes")
                color: Theme.textMuted
                font.family: Theme.fontMono
                font.pixelSize: Theme.fontMonoTiny
            }
            SegmentedControl {
                objectName: "lane-map-detail"
                visible: !header.compact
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
                enabled: map.zoom > Math.min(map.sessionZoom, Theme.laneMapZoomMin)
                onClicked: map.zoomAt(map.zoom / 1.2)
            }
            ActionButton {
                objectName: "lane-map-zoom-reset"
                text: Math.round(map.zoom * 100) + " %"
                Accessible.name: qsTr("Rétablir le zoom à 100 %")
                font.family: Theme.fontMono
                onClicked: map.actualSize()
            }
            ActionButton {
                objectName: "lane-map-zoom-in"
                text: "+"
                Accessible.name: qsTr("Agrandir la carte")
                enabled: map.zoom < Theme.graphZoomMax
                onClicked: map.zoomAt(map.zoom * 1.2)
            }
            ActionButton {
                objectName: "lane-map-lens"
                visible: !header.compact && map.canMagnify
                text: qsTr("Loupe")
                Styled.ToolTip.visible: hovered || visualFocus
                Styled.ToolTip.text: qsTr("Agrandir le couloir survolé ou sélectionné sous 70 % de zoom")
                checkable: true
                checked: map.lensOn
                onClicked: map.lensOn = checked
            }
            ActionButton {
                objectName: "lane-map-arrange-all"
                text: header.tiny ? "▦" : qsTr("Ranger")
                Accessible.name: qsTr("Ranger toute la carte")
                onClicked: {
                    if (Object.keys(map.view.placements).length || Object.keys(map.view.sessionFrames).length)
                        confirmArrange.open()
                    else map.arrangeAll()
                }
            }
            ActionButton {
                objectName: "lane-map-fit"
                text: header.tiny ? "⛶" : qsTr("Tout voir")
                Accessible.name: qsTr("Tout voir")
                onClicked: map.fit()
            }
            ActionButton {
                text: "…"
                Accessible.name: qsTr("Options de la carte")
                onClicked: options.open()
                Styled.Menu {
                    id: options
                    MenuItem {
                        text: map.view.compactCards ? qsTr("Cartes complètes") : qsTr("Cartes compactes")
                        onTriggered: map.view.compactCards = !map.view.compactCards
                    }
                    MenuItem {
                        text: map.canMagnify ? qsTr("Loupe sous 70 %") : qsTr("Loupe · accélération graphique requise")
                        enabled: map.canMagnify
                        checkable: true
                        checked: map.lensOn
                        onTriggered: map.lensOn = !map.lensOn
                    }
                    MenuItem {
                        text: map.view.revealHidden ? qsTr("Masquer les contournés") : qsTr("Afficher les contournés (%1)").arg(map.hiddenTotal)
                        enabled: map.hiddenTotal > 0 || map.view.revealHidden
                        onTriggered: map.view.revealHidden = !map.view.revealHidden
                    }
                    MenuItem {
                        text: qsTr("Aide aux gestes")
                        onTriggered: gestures.visible = !gestures.visible
                    }
                }
            }
        }
    }

    Item {
        id: surface
        anchors.top: header.inlineTools ? parent.top : header.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        clip: true
        Rectangle { anchors.fill: parent; color: Theme.bgCanvas }
        Canvas {
            id: grid
            anchors.fill: parent
            readonly property real step: Math.max(Theme.space2, Theme.gridStep * map.zoom)
            readonly property real offsetX: (pan.width / 2 - pan.contentX) % step
            readonly property real offsetY: (pan.height / 2 - pan.contentY) % step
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
            onWidthChanged: Qt.callLater(map.reframe)
            onHeightChanged: Qt.callLater(map.reframe)
            onMovementStarted: map.automatic = false
            objectName: "lane-map-pan"
            anchors.fill: parent
            // Une demi-fenêtre autour du monde permet de centrer même le premier ou le dernier cadre.
            contentWidth: width + map.worldWidth * map.zoom
            contentHeight: height + map.worldHeight * map.zoom
            leftMargin: -map.worldLeft * map.zoom
            topMargin: -map.worldTop * map.zoom
            boundsBehavior: Flickable.StopAtBounds
            // Flickable accepte le bouton gauche par défaut sous Qt 6.8.
            Component.onCompleted: {
                if ("acceptedButtons" in pan)
                    pan.acceptedButtons = Qt.LeftButton | Qt.MiddleButton
            }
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
                x: pan.width / 2
                y: pan.height / 2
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
                        z: map.highlightedSend === chainLink.modelData.id ? 0 : -1
                        readonly property bool related: map.highlightedSend ? map.highlightedSend === modelData.id
                            : !map.activeLane || modelData.source === map.activeLane || modelData.target === map.activeLane
                        opacity: related ? 1 : Theme.laneMapLinkDimmedOpacity
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            strokeColor: map.highlightedSend === chainLink.modelData.id ? Theme.focusRing : chainLink.modelData.mute ? Theme.textMuted : Theme.accent
                            strokeStyle: chainLink.modelData.mute ? ShapePath.DashLine : ShapePath.SolidLine
                            strokeWidth: Theme.laneMapLinkWidthSelected + (map.highlightedSend === chainLink.modelData.id ? Theme.focusRingWidth : 0)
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
        // Loupe ciblée : montre à 100 % le couloir sous le pointeur, sans bouger la carte.
        HoverHandler { id: lensHover }
        Rectangle {
            id: lens
            objectName: "lane-lens"
            z: 3
            readonly property point at: Qt.point((lensHover.point.position.x - pan.width / 2 + pan.contentX) / map.zoom,
                                                 (lensHover.point.position.y - pan.height / 2 + pan.contentY) / map.zoom)
            readonly property int hoverIndex: map.laneIds.findIndex((id, i) => {
                const f = map.frames[id], s = map.sizes[i]
                return !!f && !!s && at.x >= f.x && at.x <= f.x + s.w && at.y >= f.y && at.y <= f.y + s.h
            })
            readonly property int index: lensHover.hovered ? hoverIndex : map.laneIds.indexOf(map.view.currentLane)
            readonly property var frame: index < 0 ? null : map.frames[map.laneIds[index]]
            readonly property var box: index < 0 ? null : map.sizes[index]
            readonly property real inset: Theme.focusRingWidth
            // La fenêtre glisse le long du couloir : proportionnelle à la position du pointeur dans son cadre.
            function along(value, start, size, view) { return start + Math.max(0, size - view) * Math.max(0, Math.min(1, (value - start) / size)) }
            visible: map.canMagnify && map.lensOn && !!frame && map.zoom < 0.7
            width: Math.min(surface.width / 2, (box?.w ?? 0) + 2 * inset)
            height: Math.min(surface.height * 0.42, (box?.h ?? 0) + 2 * inset)
            // Ancrée du côté opposé au pointeur : le couloir visé et ses voisins restent visibles.
            x: lensHover.point.position.x < surface.width / 2 ? surface.width - width - Theme.space2 : Theme.space2
            y: Math.max(Theme.space2, Math.min(surface.height - height - Theme.space2, lensHover.point.position.y - height / 2))
            color: Theme.bgCanvas
            radius: Theme.radiusSmall
            border.color: Theme.accent
            border.width: inset
            ShaderEffectSource {
                anchors.fill: parent
                anchors.margins: lens.inset
                sourceItem: lens.visible ? world : null
                live: true
                sourceRect: lens.frame && lens.box ? Qt.rect(lens.along(lensHover.hovered ? lens.at.x : lens.frame.x, lens.frame.x, lens.box.w, width),
                                                 lens.along(lensHover.hovered ? lens.at.y : lens.frame.y, lens.frame.y, lens.box.h, height), width, height) : Qt.rect(0, 0, 0, 0)
                textureSize: Qt.size(Math.ceil(width * Screen.devicePixelRatio), Math.ceil(height * Screen.devicePixelRatio))
            }
        }
        // Le premier clic droit est annoncé une fois par session (§ 10.6).
        HintBubble {
            objectName: "lane-map-hint"
            z: 2
            id: gestures
            visible: false
            TapHandler { onTapped: gestures.visible = false }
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
