pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Shapes
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"
import "LaneMap.js" as LaneMap

// Groupe de la carte des couloirs (design system, Couloirs § 9.1) : un couloir racine, replié (en-tête et
// mini-chaîne) ou ouvert (nœuds, sous-groupes de bande et liens). Les règles de rendu sont celles des
// maquettes CarteCouloirsEnsemble et CarteCouloirsDetail ; toutes les valeurs viennent de Theme.
Item {
    id: groupItem
    required property var view
    required property var map
    required property string groupId
    readonly property var group: view.mapModel.groups[groupId]
    readonly property var box: map.layout.boxes[groupId] || ({x: 0, y: 0, w: 0, h: 0})
    readonly property var body: map.layout.bodies[groupId] || null
    readonly property bool open: !!body
    readonly property var metrics: map.metrics
    readonly property bool selected: view.selectedRoot === groupId
    readonly property var lane: group?.lane
    readonly property var measurement: view.readings[groupId + "/-1"]
    readonly property var source: {
        const sources = view.sourceModel
        const index = lane?.kind === "source" && sources ? sources.indexOf(lane.sourceId) : -1
        return index >= 0 ? sources.get(index) : null
    }
    readonly property string subtitle: {
        if (!group) return ""
        if (group.kind === "bus")
            return group.senders.length === 1 ? qsTr("1 couloir") : qsTr("%1 couloirs").arg(group.senders.length)
        if (group.kind === "output") {
            if (group.muted) return qsTr("muet")
            const sends = group.senders.length === 1 ? qsTr("1 envoi") : qsTr("%1 envois").arg(group.senders.length)
            return lane?.width ? qsTr("%1 canaux · %2").arg(lane.width).arg(sends) : sends
        }
        const inputs = source?.inputs
        return inputs?.length ? qsTr("Entrées %1").arg(inputs.map(p => p.width === 1 ? p.first : p.first + "–" + (p.first + p.width - 1)).join(", "))
                              : qsTr("%1 canaux").arg(lane?.width ?? "—")
    }
    objectName: "lane-group-" + groupId
    visible: !!group && box.w > 0
    x: box.x
    y: box.y
    width: box.w
    height: box.h
    HoverHandler { onHoveredChanged: groupItem.map.hovered = hovered ? groupItem.groupId : (groupItem.map.hovered === groupItem.groupId ? "" : groupItem.map.hovered) }

    // Cadre : radiusCard, contour line, anneau accent pour le groupe sélectionné.
    Rectangle {
        anchors.fill: parent
        radius: Theme.radiusCard
        color: groupItem.open ? Theme.bgCanvas : Theme.bgPanel
        border.width: groupItem.selected ? Theme.focusRingWidth : 1
        border.color: groupItem.selected ? Theme.accent : Theme.borderStrong
    }
    TapHandler { onTapped: groupItem.view.selectGroup(groupItem.groupId) }

    // Poignées du groupe : entrée à gauche pour un bus ou une sortie, sortie à droite.
    Repeater {
        model: groupItem.group?.kind === "source" ? ["out"] : ["in", "out"]
        delegate: Rectangle {
            required property string modelData
            width: Theme.laneMapPortSize
            height: width
            radius: width / 2
            x: modelData === "in" ? -width / 2 : groupItem.width - width / 2
            y: Theme.laneMapGroupHeaderHeight / 2 - height / 2
            color: Theme.bgCanvas
            border.color: groupItem.selected || groupItem.map.hovered === groupItem.groupId ? Theme.accent : Theme.textDisabled
            border.width: 1.5
        }
    }

    RowLayout {
        id: header
        x: Theme.laneMapGroupPadding
        width: parent.width - 2 * Theme.laneMapGroupPadding
        height: Theme.laneMapGroupHeaderHeight
        spacing: Theme.space2
        AbstractButton {
            objectName: "lane-group-toggle-" + groupItem.groupId
            Layout.preferredWidth: Theme.space4
            Layout.fillHeight: true
            Accessible.name: groupItem.open ? qsTr("Replier %1").arg(groupItem.group?.name) : qsTr("Ouvrir %1").arg(groupItem.group?.name)
            onClicked: groupItem.view.setExpanded(groupItem.groupId, !groupItem.view.expandedGroups[groupItem.groupId])
            contentItem: Text {
                text: groupItem.open ? "▾" : "›"
                color: Theme.textSecondary
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                font.pixelSize: Theme.fontCaption
            }
        }
        Label {
            objectName: "lane-group-name-" + groupItem.groupId
            text: groupItem.group?.name ?? ""
            color: Theme.textStrong
            font.weight: Font.DemiBold
            font.pixelSize: Theme.fontCaption
            elide: Text.ElideRight
            Layout.maximumWidth: groupItem.width / 3
        }
        Label {
            objectName: "lane-group-subtitle-" + groupItem.groupId
            text: groupItem.subtitle
            color: Theme.textMuted
            font.family: Theme.fontMono
            font.pixelSize: Theme.fontMonoSmall
            elide: Text.ElideRight
            Layout.fillWidth: true
            Layout.minimumWidth: 0
        }
        // Rien ne disparaît sans trace (§ 9.2 bis) : compteur des étapes masquées, clic = les montrer.
        AbstractButton {
            objectName: "lane-group-hidden-" + groupItem.groupId
            visible: (groupItem.group?.hiddenCount || 0) > 0
            Accessible.name: qsTr("%1 étapes masquées, les montrer").arg(groupItem.group?.hiddenCount || 0)
            onClicked: groupItem.view.toggleReveal(groupItem.groupId)
            contentItem: Text {
                text: qsTr("%1 masquées").arg(groupItem.group?.hiddenCount || 0)
                color: Theme.textMuted
                font.family: Theme.fontMono
                font.pixelSize: Theme.fontMonoSmall
                font.underline: groupItem.view.revealHidden[groupItem.groupId] === true
            }
        }
        Item {
            id: level
            Layout.preferredWidth: Theme.space6 * 2
            Layout.preferredHeight: Theme.space1
            Meter {
                objectName: "lane-group-meter-" + groupItem.groupId
                width: parent.height
                height: parent.width
                anchors.centerIn: parent
                rotation: 90
                meterModel: ({levels: {source: groupItem.measurement}})
                Accessible.name: qsTr("Niveau de %1").arg(groupItem.group?.name)
            }
        }
        Toggle {
            objectName: "lane-group-mute-" + groupItem.groupId
            visible: groupItem.lane?.canMute === true
            Layout.preferredWidth: Theme.laneMapGroupHeaderHeight - Theme.space2
            hint: qsTr("Muet")
            label: qsTr("M")
            Accessible.name: qsTr("Muet")
            checked: groupItem.group?.muted === true
            enabled: groupItem.view.editable
            onColor: Theme.mute
            onToggled: on => groupItem.view.monitor(groupItem.view.rowOf(groupItem.groupId), {mute: on}, false)
        }
        Toggle {
            objectName: "lane-group-solo-" + groupItem.groupId
            visible: groupItem.lane?.canSolo === true
            Layout.preferredWidth: Theme.laneMapGroupHeaderHeight - Theme.space2
            hint: qsTr("Solo")
            label: qsTr("S")
            Accessible.name: qsTr("Solo")
            checked: groupItem.group?.solo === true
            enabled: groupItem.view.editable
            onToggled: on => groupItem.view.monitor(groupItem.view.rowOf(groupItem.groupId), {solo: on}, false)
        }
    }

    Rectangle {
        y: Theme.laneMapGroupHeaderHeight
        x: 1
        width: parent.width - 2
        height: 1
        color: Theme.borderHairline
    }

    // ---- Groupe replié : mini-chaîne (vert actif, ambre contourné, violet VST3, ⑂ n, pastilles, Σ) ----
    Flow {
        objectName: "lane-group-mini-" + groupItem.groupId
        visible: !groupItem.open
        x: Theme.laneMapGroupPadding
        y: Theme.laneMapGroupHeaderHeight + Theme.laneMapGroupPadding
        width: parent.width - 2 * Theme.laneMapGroupPadding
        spacing: Theme.space1
        Repeater {
            model: groupItem.open ? [] : groupItem.group?.mini || []
            delegate: AbstractButton {
                id: chip
                required property var modelData
                readonly property var tone: modelData.kind === "bypassed" ? [Theme.bypass, Theme.bypassFaint]
                    : modelData.kind === "vst3" ? [Theme.catPlugin, Theme.catPluginBg]
                    : modelData.kind === "selector" ? [Theme.nodeMerge, Theme.nodeMergeBg]
                    : modelData.kind === "band" ? [Theme.bgCanvas, Theme[modelData.role] || Theme.textSecondary]
                    : modelData.kind === "splitter" || modelData.kind === "sum" ? [Theme.textSecondary, Theme.bgSubtle]
                    : [Theme.ok, Theme.okFaint]
                implicitHeight: Theme.laneMapMiniHeight - Theme.space1
                implicitWidth: Math.max(implicitHeight, chipText.implicitWidth + Theme.space2)
                Accessible.name: modelData.kind === "band" ? qsTr("Bande %1").arg(modelData.text) : modelData.text
                onClicked: {
                    groupItem.view.setExpanded(groupItem.groupId, true)
                    if (modelData.step) groupItem.view.selectStep(groupItem.groupId, modelData.step)
                }
                background: Rectangle {
                    radius: Theme.radiusTag
                    color: chip.tone[1]
                    border.color: chip.hovered ? Theme.focusRing : "transparent"
                }
                contentItem: Text {
                    id: chipText
                    text: chip.modelData.text
                    color: chip.tone[0]
                    font.family: Theme.fontMono
                    font.pixelSize: Theme.fontMonoTiny
                    font.weight: chip.modelData.kind === "band" ? Font.DemiBold : Font.Normal
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                }
            }
        }
    }

    // ---- Groupe ouvert -------------------------------------------------------------------------------
    Item {
        id: canvas
        visible: groupItem.open
        x: Theme.laneMapGroupPadding
        y: Theme.laneMapGroupHeaderHeight + Theme.laneMapGroupPadding
        width: groupItem.body?.width ?? 0
        height: groupItem.body?.height ?? 0

        // Sous-groupes de bande : cadre pointillé line sur fond bgCanvas, onglet sur le bord haut.
        Repeater {
            model: groupItem.open ? groupItem.group.bands : []
            delegate: Item {
                id: bandFrame
                required property var modelData
                readonly property var frame: groupItem.body.frames[modelData.id] || ({x: 0, y: 0, w: 0, h: 0})
                readonly property color bandColor: Theme[modelData.role] || Theme.textSecondary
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
                            text: groupItem.view.bandName(bandFrame.modelData)
                            color: Theme.textPrimary
                            font.pixelSize: Theme.fontSmall
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Text {
                            text: groupItem.view.bandRange(bandFrame.modelData)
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
                                enabled: groupItem.view.editable
                                Accessible.name: modelData.key === "mute" ? qsTr("Muet") : qsTr("Solo")
                                height: tabRow.height
                                onClicked: groupItem.view.monitor(groupItem.view.rowOf(bandFrame.modelData.id), {[modelData.key]: !modelData.on}, false)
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

        // Liens : fins et neutres, coudes arrondis, pointillés au passage d'une étape contournée,
        // accent pour le lien qui aboutit à l'étape sélectionnée. Ils passent sous les nœuds.
        Repeater {
            model: groupItem.open ? LaneMap.groupLinks(groupItem.group, groupItem.body, groupItem.metrics,
                                                        {x: -Theme.laneMapGroupPadding / 2, y: -Theme.laneMapGroupPadding - Theme.laneMapGroupHeaderHeight / 2, side: "bottom"}) : []
            delegate: Shape {
                id: link
                required property var modelData
                readonly property bool lit: groupItem.view.selectedStep !== "" && (modelData.target === groupItem.view.selectedStep)
                objectName: "lane-link-" + modelData.id
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: link.lit ? Theme.accent : Theme.textDisabled
                    strokeWidth: link.lit ? Theme.laneMapLinkWidthSelected : Theme.laneMapLinkWidth
                    strokeStyle: link.modelData.kind === "bypass" ? ShapePath.DashLine : ShapePath.SolidLine
                    dashPattern: [3, 3]
                    fillColor: "transparent"
                    PathSvg { path: link.modelData.path }
                }
            }
        }

        // Nœuds.
        Repeater {
            model: groupItem.open ? groupItem.group.nodes : []
            delegate: Item {
                id: node
                required property var modelData
                readonly property var place: groupItem.body.positions[modelData.id] || ({x: 0, y: 0, w: 0, h: 0})
                readonly property var row: groupItem.view.rowOf(modelData.owner)
                x: place.x
                y: place.y
                width: place.w
                height: place.h
                z: 2
                Loader {
                    anchors.fill: parent
                    sourceComponent: node.modelData.kind === "output" ? outputNode
                        : node.modelData.kind === "bypassed" ? pillNode : cardNode
                }
                Component {
                    id: cardNode
                    LaneTreatmentCard {
                        controller: groupItem.view
                        row: node.row
                        canvas: null
                        modelData: node.modelData.step
                        index: node.row ? node.row.steps.findIndex(s => s.id === node.modelData.id) : -1
                        mapped: true
                        headerOnly: groupItem.map.compact
                        x: 0
                        y: 0
                        width: node.width
                    }
                }
                Component {
                    id: pillNode
                    LaneMapPill {
                        view: groupItem.view
                        node: node.modelData
                        row: node.row
                    }
                }
                Component {
                    id: outputNode
                    Rectangle {
                        objectName: "lane-output-" + groupItem.groupId
                        radius: Theme.radiusCard
                        color: Theme.bgPanel
                        border.color: Theme.borderStrong
                        Column {
                            x: Theme.space3
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2
                            Text { text: qsTr("Sortie"); color: Theme.textStrong; font.weight: Font.DemiBold; font.pixelSize: Theme.fontCaption }
                            Text {
                                width: node.width - 2 * Theme.space3
                                text: groupItem.view.destinationsText(node.modelData.destinations)
                                color: Theme.textMuted
                                elide: Text.ElideRight
                                font.family: Theme.fontMono
                                font.pixelSize: Theme.fontMonoTiny
                            }
                        }
                    }
                }
                // Poignées d'entrée et de sortie (cercles creux).
                Repeater {
                    model: (node.modelData.kind === "sum" ? [] : ["in"]).concat(node.modelData.kind === "splitter" || node.modelData.kind === "output" ? [] : ["out"])
                    delegate: Rectangle {
                        required property string modelData
                        width: Theme.laneMapPortSize
                        height: width
                        radius: width / 2
                        x: (modelData === "in" ? 0 : node.width) - width / 2
                        y: Math.min(node.height, Theme.laneMapNodeHeaderHeight) / 2 - height / 2
                        color: Theme.bgCanvas
                        border.color: Theme.textDisabled
                        border.width: 1.5
                    }
                }
                // Poignées numérotées : bord bas du répartiteur, bord gauche de la somme, couleur de la bande.
                Repeater {
                    model: node.modelData.bandHandles || []
                    delegate: Rectangle {
                        required property var modelData
                        readonly property var point: LaneMap.handlePoint(node.modelData, {x: 0, y: 0, w: node.width, h: node.height}, modelData.handle, groupItem.metrics)
                        objectName: "lane-handle-" + node.modelData.id + "-" + modelData.number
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
