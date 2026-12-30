pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Shapes
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"
import "LaneMap.js" as LaneMap

// Carte d'un couloir (design system, Couloirs § 10) : nœuds placés librement, sous-groupes de bande,
// liens neutres, renvois à gauche (source, couloirs qui arrivent) et à droite (envois, sorties).
// Toutes les valeurs viennent de Theme ; la disposition vient de LaneMap.js (mapLayout).
Item {
    id: laneItem
    required property var view
    required property var canvas
    required property string laneId
    signal frameMoved(point delta)
    signal frameReleased()
    readonly property var metrics: canvas.metrics
    readonly property var map: LaneMap.laneMap(view.lanes, laneId, view.mapOptions(laneId))
    readonly property var lane: map?.lane ?? null
    property var live: ({})
    property var dragOrigin: ({})
    readonly property var layout: map ? LaneMap.mapLayout(map, metrics, Object.assign({}, view.placementsFor(laneId), live))
                                      : ({positions: {}, frames: {}, width: 0, height: 0})
    readonly property var links: map ? LaneMap.mapLinks(map, layout, metrics) : []
    // Position d'une poignée d'entrée ou de sortie dans son bloc : celle du lien qui y aboutit (côté choisi
    // selon la position des blocs), sinon la place par défaut.
    // Point d'attache glissé puis lâché sur le bord du bloc : côté et position enregistrés pour son lien.
    function dropPort(nodeItem, nodeId, handle, scenePoint) {
        const link = laneItem.links.find(l => (l.source === nodeId && l.sourceHandle === handle)
                                             || (l.target === nodeId && l.targetHandle === handle))
        if (!link) return
        const p = nodeItem.mapFromItem(null, scenePoint.x, scenePoint.y)
        const snap = LaneMap.snapPort(p.x, p.y, nodeItem.width, nodeItem.height)
        const end = link.source === nodeId && link.sourceHandle === handle ? "from" : "to"
        laneItem.view.savePortSide(laneItem.laneId, link.key, end, snap.side, snap.at)
    }
    function portOffset(nodeId, handle) {
        const box = laneItem.layout?.positions?.[nodeId]
        const link = laneItem.links.find(l => (l.source === nodeId && l.sourceHandle === handle)
                                             || (l.target === nodeId && l.targetHandle === handle))
        const p = box && link ? (link.source === nodeId && link.sourceHandle === handle ? link.from : link.to) : null
        return p ? {x: p.x - box.x, y: p.y - box.y} : null
    }
    readonly property real chrome: Theme.laneMapGroupHeaderHeight + Theme.laneMapGroupPadding
    readonly property real pad: Theme.laneMapGroupPadding
    readonly property string hoveredPortal: map?.nodes.find(n => n.kind === "send" ?
        laneId + "→" + n.target === canvas.highlightedSend :
        n.kind === "arrival" && n.lane + "→" + laneId === canvas.highlightedSend)?.id ?? ""
    function endpoint(id) {
        const node = map?.nodes.find(n => n.id === id)
        if (node?.step) return view.title(view.lanes.find(l=>l.id === node.owner) ?? lane, node.step)
        if (node?.kind === "physical") return qsTr("Sorties physiques")
        if (node?.kind === "disconnected") return qsTr("Non raccordé")
        return node?.name || (node?.kind === "spectrum" ? qsTr("Mesures") : node?.kind === "pad" ? qsTr("Pad X/Y") : lane?.name || id)
    }
    objectName: "lane-map-lane-" + laneId
    visible: !!map
    readonly property real naturalWidth: layout.width + 2 * pad
    readonly property real naturalHeight: layout.height + chrome + pad
    readonly property var requestedSize: canvas.liveSizes[laneId] || view.sessionFrames[laneId] || ({})
    width: Math.max(naturalWidth, requestedSize.w || 0)
    height: Math.max(naturalHeight, requestedSize.h || 0)

    // Une tuile vit tant que son nœud existe : chaque confirmation du moteur recalcule la carte, et recréer les tuiles
    // couperait le geste en cours sur l'une d'elles. Un nœud retiré garde sa description jusqu'à la fin de sa tuile.
    property var nodesById: ({})
    property var nodeIds: []
    function keepNodes() {
        const nodes = map?.nodes ?? [], next = {}, ids = nodes.map(n => n.id)
        for (const id of nodeIds) next[id] = nodesById[id]
        for (const n of nodes) next[n.id] = n
        nodesById = next
        if (JSON.stringify(ids) !== JSON.stringify(nodeIds)) nodeIds = ids
    }
    onMapChanged: keepNodes()
    Component.onCompleted: keepNodes()
    // Boîte d'un nœud en coordonnées de la surface (liens entre les couloirs).
    function nodeBox(id) {
        const p = layout.positions[id]
        return p ? {x: x + pad + p.x, y: y + chrome + p.y, w: p.w, h: p.h} : null
    }
    // Dépôt depuis la bibliothèque (glisser une tuile sur un lien) : le point d'insertion le plus proche
    // du pointeur, s'il accepte ce traitement. point : coordonnées de la surface.
    readonly property bool acceptsSteps: lane?.kind !== "entry" && lane?.kind !== "exit"
    function offerAt(offer, point) {
        if (!map || !acceptsSteps) return null
        for (const link of LaneMap.insertionLinks(map, links)) {
            const mx = x + pad + link.mid.x, my = y + chrome + link.mid.y
            if (Math.abs(point.x - mx) > Theme.controlHeight || Math.abs(point.y - my) > Theme.controlHeight) continue
            const choices = LaneMap.insertionChoices(view.lanes, link, view.mapOptions(laneId))
            if (offer.tool) {
                const entry = view.matchingOffer(view.rowOf(link.owner), offer)
                const position = choices.candidates.find(c => entry?.after.includes(c))
                if (position !== undefined) return {owner: link.owner, after: position, link: link.id}
                continue
            }
            const choice = choices.library
                .find(c => LaneMap.sameOffer(c.entry, offer))
            if (choice && !choice.reason) return {owner: link.owner, after: choice.after ?? null, link: link.id}
        }
        return null
    }
    function moveNode(id, delta) {
        if (!dragOrigin[id]) {
            const p = id === "#routing" ? layout.routing : layout.positions[id]
            if (!p) return
            dragOrigin = Object.assign({}, dragOrigin, {[id]: {x: p.x, y: p.y}})
        }
        const o = dragOrigin[id]
        live = Object.assign({}, live, {[id]: {x: Math.max(0, o.x + delta.x / canvas.zoom), y: Math.max(0, o.y + delta.y / canvas.zoom)}})
    }
    function releaseNode(id) {
        const p = live[id]
        if (p) view.savePlacement(laneId, id, p)
        const next = Object.assign({}, live), origins = Object.assign({}, dragOrigin)
        delete next[id]
        delete origins[id]
        live = next
        dragOrigin = origins
    }

    // ---- Cadre du couloir : titre, compte, « Cadrer ↗ » ; on le déplace par son titre ----
    readonly property bool muted: lane?.mute === true
    LaneBackdrop {
        id: backdrop
        objectName: "lane-backdrop-" + laneItem.laneId
        kind: laneItem.lane?.kind ?? ""
        radius: Theme.radiusCard
        border.color: laneItem.view.currentLane === laneItem.laneId ? Theme.accent : Theme.borderStrong
    }
    Shape {
        anchors.fill: parent
        visible: laneItem.muted
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: Theme.stateDangerText
            strokeWidth: Theme.focusRingWidth
            strokeStyle: ShapePath.DashLine
            dashPattern: [3, 3]
            fillColor: "transparent"
            PathRectangle { x: 1; y: 1; width: laneItem.width - 2; height: laneItem.height - 2; radius: Theme.radiusCard }
        }
    }
    component FrameDrag: DragHandler {
        target: null
        onActiveChanged: if (!active) laneItem.frameReleased()
        onActiveTranslationChanged: if (active) laneItem.frameMoved(Qt.point(centroid.scenePosition.x - centroid.scenePressPosition.x,
                                                                               centroid.scenePosition.y - centroid.scenePressPosition.y))
    }
    // Sur une carte réduite, la prise déborde sous le bandeau pour rester saisissable. Elle est derrière les blocs :
    // leurs clics et leurs gestes passent d'abord.
    Item {
        objectName: "lane-drag-" + laneItem.laneId
        width: parent.width
        height: Math.min(parent.height, Theme.controlHeight / laneItem.canvas.zoom)
        FrameDrag {}
    }
    Item {
        id: frameHeader
        Rectangle {
            anchors.fill: parent
            anchors.margins: Theme.laneMapLinkWidthSelected
            topLeftRadius: Theme.radiusCard
            topRightRadius: Theme.radiusCard
            color: laneItem.muted ? Theme.dangerBg : backdrop.header
        }
        TapHandler {
            onSingleTapped: laneItem.view.selectLaneOnly(laneItem.laneId)
            onDoubleTapped: laneItem.view.openLane(laneItem.laneId)
        }
        width: parent.width
        height: Theme.laneMapGroupHeaderHeight
        FrameDrag {}
        TapHandler {
            acceptedButtons: Qt.RightButton
            onTapped: eventPoint => laneItem.canvas.menus.openLane(laneItem.laneId, frameHeader, eventPoint.position)
        }
        RowLayout {
            x: Theme.laneMapGroupPadding
            width: parent.width - 2 * Theme.laneMapGroupPadding
            height: parent.height
            spacing: Theme.space2
            Rectangle {
                width: Theme.space1
                height: Theme.subtleHeight
                color: backdrop.stripe
                radius: Theme.radiusTag
            }
            LaneKindBadge { kind: laneItem.lane?.kind ?? "" }
            Label {
                Layout.maximumWidth: frameHeader.width / 2
                elide: Text.ElideRight
                text: laneItem.map?.name ?? ""
                color: Theme.textStrong
                font.weight: Font.DemiBold
                font.pixelSize: Theme.fontTitle
            }
            Label {
                Layout.fillWidth: true
                text: laneItem.view.laneMeta(laneItem.laneId)
                color: Theme.textMuted
                elide: Text.ElideRight
                font.family: Theme.fontMono
                font.pixelSize: Theme.fontMonoSmall
            }
            LaneMonitor { view: laneItem.view; lane: laneItem.lane; frame: true }
            ActionButton {
                objectName: "lane-frame-open-" + laneItem.laneId
                variant: "subtle"
                text: qsTr("Cadrer ↗")
                onClicked: laneItem.view.openLane(laneItem.laneId)
            }
        }
        Rectangle { y: parent.height - 1; width: parent.width; height: 1; color: Theme.borderHairline }
    }

    Rectangle {
        id: grip
        objectName: "lane-resize-" + laneItem.laneId
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        width: laneItem.pad
        height: laneItem.pad
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Redimensionner %1 avec les flèches, Entrée pour rétablir la taille").arg(laneItem.lane?.name ?? "")
        function resetSize() { laneItem.view.resetFrameSize(laneItem.laneId) }
        function grow(dx, dy) {
            laneItem.view.resizeFrame(laneItem.laneId, {
                w: Math.max(laneItem.naturalWidth, laneItem.width + dx),
                h: Math.max(laneItem.naturalHeight, laneItem.height + dy)
            })
        }
        border.color: activeFocus ? Theme.focusRing : "transparent"
        Accessible.onPressAction: resetSize()
        Keys.onReturnPressed: resetSize()
        Keys.onSpacePressed: resetSize()
        Keys.onRightPressed: grow(16, 0)
        Keys.onLeftPressed: grow(-16, 0)
        Keys.onUpPressed: grow(0, -16)
        Keys.onDownPressed: grow(0, 16)
        TapHandler { onDoubleTapped: grip.resetSize() }
        z: 5
        color: "transparent"
        Text {
            anchors.centerIn: parent
            text: "◢"
            color: Theme.textSecondary
            font.pixelSize: Theme.fontNormal
        }
        HoverHandler { cursorShape: Qt.SizeFDiagCursor }
        DragHandler {
            target: null
            property real startWidth: 0
            property real startHeight: 0
            onActiveChanged: {
                if (active) {
                    startWidth = laneItem.width
                    startHeight = laneItem.height
                } else {
                    laneItem.canvas.releaseSize(laneItem.laneId)
                }
            }
            onActiveTranslationChanged: if (active) laneItem.canvas.stretchFrame(laneItem.laneId, {
                w: Math.max(laneItem.naturalWidth, startWidth + (centroid.scenePosition.x - centroid.scenePressPosition.x) / laneItem.canvas.zoom),
                h: Math.max(laneItem.naturalHeight, startHeight + (centroid.scenePosition.y - centroid.scenePressPosition.y) / laneItem.canvas.zoom)
            })
        }
    }

    Item {
        id: body
        x: laneItem.pad
        y: laneItem.chrome
        width: laneItem.layout.width
        height: laneItem.layout.height

        // Sous-groupes de bande : cadre pointillé sur fond bgCanvas, onglet numéroté sur le bord haut.
        Repeater {
            model: laneItem.map?.bands ?? []
            delegate: Item {
                id: bandFrame
                required property var modelData
                readonly property var frame: laneItem.layout.frames[modelData.id] || ({x: 0, y: 0, w: 0, h: 0})
                readonly property color bandColor: Theme[modelData.role] || Theme.textSecondary
                readonly property var row: laneItem.view.rowOf(modelData.id)
                objectName: "lane-band-" + modelData.id
                x: frame.x
                y: frame.y
                width: frame.w
                height: frame.h
                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeColor: Theme.borderStrong
                        strokeWidth: 1
                        strokeStyle: ShapePath.DashLine
                        dashPattern: [3, 3]
                        fillColor: Theme.bgCanvas
                        PathRectangle { x: 0.5; y: 0.5; width: bandFrame.width - 1; height: bandFrame.height - 1; radius: Theme.radiusCard }
                    }
                }
                Rectangle {
                    id: tab
                    x: Theme.space3
                    y: -height / 2
                    height: Theme.laneMapBandTabHeight
                    width: tabRow.implicitWidth + Theme.space2
                    radius: Theme.radiusTag
                    color: Theme.bgPanel
                    border.color: Theme.borderStrong
                    TapHandler {
                        acceptedButtons: Qt.RightButton
                        onTapped: eventPoint => laneItem.canvas.menus.openBand(bandFrame.modelData, bandFrame.row, tab, eventPoint.position)
                    }
                    Row {
                        id: tabRow
                        x: Theme.space1
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.space1
                        Rectangle {
                            width: Theme.laneMapHandleSize
                            height: width
                            radius: Theme.radiusTag
                            color: bandFrame.bandColor
                            anchors.verticalCenter: parent.verticalCenter
                            Text {
                                anchors.centerIn: parent
                                text: bandFrame.modelData.number
                                color: Theme.bgCanvas
                                font.family: Theme.fontMono
                                font.pixelSize: Theme.fontMonoTiny
                                font.weight: Font.DemiBold
                            }
                        }
                        Text {
                            text: laneItem.view.bandName(bandFrame.modelData)
                            color: Theme.textPrimary
                            font.pixelSize: Theme.fontSmall
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Text {
                            text: laneItem.view.bandRange(bandFrame.modelData)
                            color: Theme.textMuted
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.fontMonoTiny
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Repeater {
                            model: [{key: "mute", text: qsTr("M"), allowed: bandFrame.modelData.canMute, on: bandFrame.modelData.mute},
                                    {key: "solo", text: qsTr("S"), allowed: bandFrame.modelData.canSolo, on: bandFrame.modelData.solo}]
                            delegate: AbstractButton {
                                id: bandSwitch
                                required property var modelData
                                visible: modelData.allowed === true
                                objectName: "lane-band-" + modelData.key + "-" + bandFrame.modelData.id
                                enabled: laneItem.view.editable
                                Accessible.name: modelData.key === "mute" ? qsTr("Muet") : qsTr("Solo")
                                height: tabRow.height
                                onClicked: laneItem.view.monitor(bandFrame.row, {[modelData.key]: !modelData.on}, false)
                                contentItem: Text {
                                    verticalAlignment: Text.AlignVCenter
                                    text: bandSwitch.modelData.text
                                    color: bandSwitch.modelData.on ? (bandSwitch.modelData.key === "mute" ? Theme.mute : Theme.accent) : Theme.textMuted
                                    font.family: Theme.fontMono
                                    font.pixelSize: Theme.fontMonoTiny
                                }
                            }
                        }
                    }
                }
            }
        }

        // Liens : fins et neutres, coudes arrondis, pointillés à travers une étape contournée ou vers un
        // envoi muet ; accent pour le lien de l'étape sélectionnée et celui du renvoi survolé. Sous les nœuds.
        Repeater {
            model: laneItem.links
            delegate: Shape {
                id: link
                required property var modelData
                readonly property bool picked: laneItem.canvas.selectedLink !== "" && modelData.key === laneItem.canvas.selectedLink
                readonly property bool lit: picked || (laneItem.view.selectedStep !== "" && (modelData.target === laneItem.view.selectedStep))
                                            || (laneItem.hoveredPortal !== "" && (modelData.target === laneItem.hoveredPortal || modelData.source === laneItem.hoveredPortal))
                objectName: "lane-link-" + modelData.id
                anchors.fill: parent
                // Lien choisi (menu ouvert, point survolé) : au-dessus des autres, qui s'atténuent.
                z: picked ? 1 : 0
                opacity: laneItem.canvas.selectedLink === "" || picked ? 1 : Theme.laneMapLinkDimmedOpacity
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: link.lit ? Theme.accent : Theme.textDisabled
                    strokeWidth: link.lit ? Theme.laneMapLinkWidthSelected : Theme.laneMapLinkWidth
                    strokeStyle: link.modelData.kind === "chain" ? ShapePath.SolidLine : ShapePath.DashLine
                    dashPattern: [3, 3]
                    fillColor: "transparent"
                    PathSvg { path: link.modelData.path }
                }
            }
        }

        // Point d'insertion et trace des étapes cachées, au milieu de chaque lien de la chaîne (§ 10.4, 10.5) :
        // pastille ambre « n » quand le lien traverse des étapes cachées ; « + » au survol. Clic ou clic droit :
        // menu « Insérer ici ».
        Repeater {
            model: laneItem.acceptsSteps && laneItem.map ? LaneMap.insertionLinks(laneItem.map, laneItem.links) : []
            delegate: Item {
                id: spot
                required property var modelData
                readonly property int hiddenHere: modelData.skipped.length
                objectName: "lane-spot-" + modelData.id
                x: modelData.mid.x - width / 2
                y: modelData.mid.y - height / 2
                width: Theme.controlHeight
                height: Theme.controlHeight
                z: 3
                activeFocusOnTab: true
                Accessible.role: Accessible.Button
                Accessible.name: qsTr("Insérer entre %1 et %2").arg(laneItem.endpoint(modelData.source)).arg(laneItem.endpoint(modelData.target))
                function open() { laneItem.canvas.frameSpot(spot); laneItem.canvas.menus.openLink(modelData, spot, Qt.point(width/2,height/2), laneItem.laneId) }
                Keys.onReturnPressed: open()
                Keys.onSpacePressed: open()
                Accessible.onPressAction: open()
                HoverHandler {
                    id: spotHover
                    onHoveredChanged: {
                        if (hovered) laneItem.canvas.hoveredLink = spot.modelData.key
                        else if (laneItem.canvas.hoveredLink === spot.modelData.key) laneItem.canvas.hoveredLink = ""
                    }
                }
                TapHandler {
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onTapped: spot.open()
                }
                Rectangle {
                    objectName: "lane-hidden-" + spot.modelData.id
                    visible: spot.hiddenHere > 0
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.top
                    height: Theme.laneMapHandleSize + Theme.space1
                    width: Math.max(height, hiddenCount.implicitWidth + Theme.space2)
                    radius: height / 2
                    color: Theme.bgCanvas
                    border.color: Theme.bypass
                    Text {
                        id: hiddenCount
                        anchors.centerIn: parent
                        text: spot.hiddenHere
                        color: Theme.bypass
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.fontMonoTiny
                    }
                }
                readonly property bool target: laneItem.view.dropHint?.link === modelData.id
                Rectangle {
                    objectName: "lane-plus-" + spot.modelData.id
                    color: spot.target || spotHover.hovered || spot.activeFocus ? Theme.accentFaint : Theme.bgCanvas
                    anchors.centerIn: parent
                    width: Theme.laneMapHandleSize + Theme.space1
                    height: width
                    radius: width / 2
                    border.color: spot.activeFocus || spotHover.hovered || spot.target ? Theme.accent : Theme.actionBorder
                    border.width: spot.activeFocus ? Theme.focusRingWidth : 1
                    Text {
                        anchors.centerIn: parent
                        text: "+"
                        color: spot.activeFocus || spotHover.hovered || spot.target ? Theme.accent : Theme.textSecondary
                        font.pixelSize: Theme.fontCaption
                    }
                }
                ToolTip.visible: spotHover.hovered
                ToolTip.text: spot.hiddenHere > 0 ? qsTr("%1 étapes cachées ici · clic : insérer ou les afficher").arg(spot.hiddenHere)
                                                  : qsTr("Clic : insérer une étape ici")
            }
        }

        Rectangle {
            id: routing
            readonly property var box: laneItem.layout.routing
            objectName: "lane-routing-" + laneItem.laneId
            visible: !!box
            x: box?.x ?? 0
            y: box?.y ?? 0
            width: box?.w ?? 0
            height: box?.h ?? 0
            radius: Theme.radiusCard
            color: Theme.bgSurface
            border.color: Theme.catOutLine
            z: 1
            RowLayout {
                x: Theme.space3
                width: parent.width - 2 * x
                height: Theme.laneMapNodeHeaderHeight
                Label {
                    text: qsTr("Routage")
                    color: Theme.textStrong
                    font.pixelSize: Theme.fontNormal
                    font.weight: Font.DemiBold
                    Layout.fillWidth: true
                    DragHandler {
                        target: null
                        onActiveTranslationChanged: laneItem.moveNode("#routing", activeTranslation)
                        onActiveChanged: if (!active) laneItem.releaseNode("#routing")
                    }
                }
                ActionButton {
                    objectName: "lane-edit-routing-" + laneItem.laneId
                    text: qsTr("Régler")
                    variant: "subtle"
                    Accessible.name: qsTr("Régler les envois de %1").arg(laneItem.map?.name ?? "")
                    enabled: laneItem.view.editable
                    onClicked: laneItem.view.editDestinations(laneItem.laneId)
                }
            }
        }

        // Nœuds.
        Repeater {
            model: laneItem.nodeIds
            delegate: Item {
                id: node
                required property int index
                readonly property var modelData: laneItem.nodesById[laneItem.nodeIds[index]]
                readonly property var place: laneItem.layout.positions[modelData.id] || ({x: 0, y: 0, w: 0, h: 0})
                readonly property var row: laneItem.view.rowOf(modelData.owner)
                readonly property bool io: LaneMap.isIo(modelData)
                objectName: "lane-node-" + modelData.id
                x: place.x
                y: place.y
                width: place.w
                height: place.h
                z: 2
                Loader {
                    anchors.fill: parent
                    sourceComponent: node.io ? portalNode : LaneMap.isBar(node.modelData) ? barNode : node.modelData.kind === "bypassed" ? pillNode
                                     : node.modelData.kind === "beat" ? beatNode : node.modelData.kind === "spectrum" ? spectrumNode : node.modelData.kind === "note" ? noteNode
                                     : node.modelData.kind === "pad" ? padNode : cardNode
                }
                Component {
                    id: noteNode
                    ActionButton {
                        id: annotation
                        text: laneItem.view.notes[node.modelData.point] || ""
                        Accessible.name: qsTr("Modifier la note · %1").arg(text)
                        contentItem: Text {
                            text: annotation.text
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            elide: Text.ElideRight
                            color: Theme.textPrimary
                            font.pixelSize: Theme.fontSmall
                        }
                        onClicked: laneItem.view.editNote(node.modelData.point)
                        TapHandler {
                            acceptedButtons: Qt.RightButton
                            onTapped: eventPoint => noteMenu.popup(annotation, eventPoint.position)
                        }
                        LaneMapMenu {
                            id: noteMenu
                            LaneMapMenuItem {
                                text: qsTr("Ajouter depuis la bibliothèque…")
                                onTriggered: laneItem.view.openLibraryAt(node.modelData.owner, [node.modelData.after === "entry" ? null : node.modelData.after])
                            }
                            LaneMapMenuItem {
                                text: qsTr("Modifier la note…")
                                onTriggered: laneItem.view.editNote(node.modelData.point)
                            }
                        }
                    }
                }
                Component {
                    id: cardNode
                    LaneTreatmentCard {
                        id: stepCard
                        opacity: laneItem.muted && !activeFocus ? Theme.bypassedOpacity : 1
                        Connections {
                            target: laneItem.view
                            function onReturnToCard() {
                                if (stepCard.chosen && stepCard.visible && laneItem.view.selectedOwner === node.row?.owner.id)
                                    stepCard.forceActiveFocus(Qt.TabFocusReason)
                            }
                        }
                        controller: laneItem.view
                        row: node.row
                        canvas: null
                        modelData: node.modelData.step
                        index: node.row ? node.row.steps.findIndex(s => s.id === node.modelData.id) : -1
                        mapped: true
                        headerOnly: laneItem.view.compactCards
                        x: 0
                        y: 0
                        width: node.width
                        height: node.height
                        onMenuRequested: (item, position) => laneItem.canvas.menus.openStep(node.modelData, node.row, item, position)
                        onDragMoved: delta => laneItem.moveNode(node.modelData.id, delta)
                        onDragEnded: laneItem.releaseNode(node.modelData.id)
                    }
                }
                Component {
                    id: barNode
                    LaneMapBar {
                        view: laneItem.view
                        node: node.modelData
                        row: node.row
                        onMenuRequested: (item, position) => laneItem.canvas.menus.openStep(node.modelData, node.row, item, position)
                        onDragMoved: delta => laneItem.moveNode(node.modelData.id, delta)
                        onDragEnded: laneItem.releaseNode(node.modelData.id)
                    }
                }
                Component {
                    id: pillNode
                    LaneMapPill {
                        view: laneItem.view
                        node: node.modelData
                        row: node.row
                        onMenuRequested: (item, position) => laneItem.canvas.menus.openStep(node.modelData, node.row, item, position)
                        onDragMoved: delta => laneItem.moveNode(node.modelData.id, delta)
                        onDragEnded: laneItem.releaseNode(node.modelData.id)
                    }
                }
                Component {
                    id: beatNode
                    ActionButton {
                        id: beatCard
                        objectName: "lane-beat-" + node.modelData.point
                        readonly property var status: laneItem.view.beatFrame
                        text: qsTr("Tempo · %1").arg(laneItem.view.beatLabel)
                        contentItem: ColumnLayout {
                            spacing: Theme.space1
                            Label {
                                Layout.fillWidth: true
                                text: laneItem.view.compactCards ? qsTr("Tempo · %1").arg(laneItem.view.beatLabel) : beatCard.status?.mode === "metronome" ? qsTr("Métronome") : qsTr("Détection de tempo")
                                elide: Text.ElideRight
                                font.bold: true
                                color: laneItem.view.beatWarning ? Theme.warn : Theme.textStrong
                            }
                            RowLayout {
                                visible: !laneItem.view.compactCards
                                Rectangle {
                                    implicitWidth: Theme.space3
                                    implicitHeight: width
                                    radius: width/2
                                    color: beatCard.status?.tick ? Theme.accent : Theme.borderHairline
                                }
                                Label {
                                    text: laneItem.view.beatLabel
                                    font.pixelSize: Theme.fontTitle
                                    color: laneItem.view.beatWarning || beatCard.status?.lost ? Theme.warn : Theme.accent
                                }
                            }
                            Label {
                                visible: !laneItem.view.compactCards
                                text: laneItem.view.beatWarning ? qsTr("Voir l’inspecteur") : !beatCard.status ? qsTr("Choisir les canaux") : beatCard.status.mode === "audio" ? qsTr("Autonome")
                                    : beatCard.status.mode === "metronome" ? qsTr("Métronome · Cue") : beatCard.status.mode === "follow" ? qsTr("Suivi Link") : qsTr("Pilotage Link")
                                color: Theme.textSecondary
                            }
                        }
                        onClicked: laneItem.view.openBeat(node.modelData.point)
                        DragHandler {
                            target: null
                            onActiveChanged: if (!active) laneItem.releaseNode(node.modelData.id)
                            onActiveTranslationChanged: if (active) laneItem.moveNode(node.modelData.id, Qt.point(
                                centroid.scenePosition.x - centroid.scenePressPosition.x, centroid.scenePosition.y - centroid.scenePressPosition.y))
                        }
                    }
                }
                Component {
                    id: padNode
                    LaneMapPad {
                        view: laneItem.view
                        node: node.modelData
                        onDragMoved: delta => laneItem.moveNode(node.modelData.id, delta)
                        onDragEnded: laneItem.releaseNode(node.modelData.id)
                    }
                }
                Component {
                    id: spectrumNode
                    LaneMapSpectrum {
                        view: laneItem.view
                        node: node.modelData
                        onDragMoved: delta => laneItem.moveNode(node.modelData.id, delta)
                        onDragEnded: laneItem.releaseNode(node.modelData.id)
                    }
                }
                Component {
                    id: portalNode
                    LaneMapPortal {
                        view: laneItem.view
                        node: node.modelData
                        lane: laneItem.lane
                        lit: laneItem.hoveredPortal === node.modelData.id
                        readonly property string sendId: sending ? laneItem.laneId + "→" + target : target + "→" + laneItem.laneId
                        onHoveredChanged: {
                            if (hovered && navigable) laneItem.canvas.hoveredEnd = this
                            else if (laneItem.canvas.hoveredEnd === this) laneItem.canvas.hoveredEnd = null
                        }
                        onActiveFocusChanged: {
                            if (activeFocus && navigable) laneItem.canvas.focusedEnd = this
                            else if (laneItem.canvas.focusedEnd === this) laneItem.canvas.focusedEnd = null
                        }
                        onMenuRequested: (item, position) => laneItem.canvas.menus.openPortal(node.modelData, laneItem.laneId, item, position)
                        readonly property string placementId: node.modelData.kind === "send" ? "#routing" : node.modelData.id
                        onDragMoved: delta => laneItem.moveNode(placementId, delta)
                        onDragEnded: laneItem.releaseNode(placementId)
                    }
                }
                // Poignées d'entrée et de sortie (cercles creux).
                Repeater {
                    model: (node.modelData.kind === "sum" || ["source", "arrival", "entry"].includes(node.modelData.kind) ? [] : ["in"])
                        .concat(node.modelData.kind === "splitter" || ["send", "physical", "exit", "disconnected"].includes(node.modelData.kind) ? [] : ["out"])
                    delegate: Rectangle {
                        required property string modelData
                        readonly property var at: laneItem.portOffset(node.modelData.id, modelData)
                        objectName: "lane-port-" + node.modelData.id + "-" + modelData
                        HoverHandler { cursorShape: Qt.SizeAllCursor }
                        DragHandler {
                            target: null
                            enabled: !!parent.at
                            onActiveChanged: if (!active) laneItem.dropPort(node, node.modelData.id, parent.modelData, centroid.scenePosition)
                        }
                        width: Theme.laneMapPortSize
                        height: width
                        radius: width / 2
                        x: (at ? at.x : (modelData === "in" ? 0 : node.width)) - width / 2
                        y: (at ? at.y : (node.io ? node.height : Math.min(node.height, Theme.laneMapNodeHeaderHeight)) / 2) - height / 2
                        color: Theme.bgCanvas
                        border.color: Theme.textDisabled
                        border.width: Theme.laneMapLinkWidth
                    }
                }
                // Poignées numérotées : bord droit du répartiteur, bord gauche de la somme, à hauteur de la rangée de la bande.
                Repeater {
                    model: node.modelData.bandHandles || []
                    delegate: Rectangle {
                        required property var modelData
                        readonly property var point: laneItem.portOffset(node.modelData.id, modelData.handle) ?? LaneMap.handlePoint(node.modelData,
                            {x: 0, y: 0, w: node.width, h: node.height, mids: node.place.mids?.map(v => v - node.place.y)}, modelData.handle, laneItem.metrics)
                        objectName: "lane-handle-" + node.modelData.id + "-" + modelData.number
                        HoverHandler { cursorShape: Qt.SizeAllCursor }
                        DragHandler {
                            target: null
                            onActiveChanged: if (!active) laneItem.dropPort(node, node.modelData.id, parent.modelData.handle, centroid.scenePosition)
                        }
                        width: Theme.laneMapHandleSize
                        height: width
                        radius: Theme.radiusTag
                        x: point.x - width / 2
                        y: point.y - height / 2
                        color: Theme[modelData.role] || Theme.textSecondary
                        Text {
                            anchors.centerIn: parent
                            text: parent.modelData.number
                            color: Theme.bgCanvas
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.fontMonoTiny
                            font.weight: Font.DemiBold
                        }
                    }
                }
            }
        }
    }
}
