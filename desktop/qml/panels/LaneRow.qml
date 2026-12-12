pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Shapes
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"
import "../dsp"
import "LanePresentation.js" as Presentation

Column {
    id: laneRow
    required property var controller
    required property var row
    readonly property var source: {
        const sources=controller.sourceModel
        const index=lane.kind==="source" && sources ? sources.indexOf(lane.sourceId) : -1
        return index>=0 ? sources.get(index) : null
    }
    readonly property var measurement: controller.readings[row.owner.id + "/-1"]
    property string sectionTitle
    readonly property var lane: row.lane
    readonly property var step: controller.selectedOwner === row.owner.id ? controller.currentStep : null
    readonly property var feeders: row.depth || lane.kind === "source" ? [] : controller.lanes.filter(l => l.destinations?.some(d => d.laneId === lane.id))
    spacing: 4
    function spectrumOnScreen(viewport) {
        if (!spectrum.visible || spectrum.width<=0 || spectrum.height<=0) return false
        const first=spectrum.mapToItem(viewport,0,0)
        const last=spectrum.mapToItem(viewport,spectrum.width,spectrum.height)
        return last.x>0 && last.y>0 && first.x<viewport.width && first.y<viewport.height
    }
    function accepts(source, after) {
        return controller.editable && !!source?.offer && !source.offer.reason && controller.matchingOffer(row, source.offer)?.after?.includes(after);
    }
    function wireBounds(target) {
        const point=strip.mapToItem(target,0,0)
        return {x:point.x,y:point.y,width:strip.width,height:strip.height}
    }
    function findRow(owner) {
        if (row.owner.id === owner) return laneRow
        for (let i=0;i<bandItems.count;i++) {
            const found=bandItems.itemAt(i)?.rowItem?.findRow(owner)
            if (found) return found
        }
        return null
    }
    function childAt(pointer,x,y) {
        for (let i=0;i<bandItems.count;i++) {
            const box=bandItems.itemAt(i)
            if (!box) continue
            const p=pointer.mapToItem(box,x,y)
            if (p.x>=0 && p.x<=box.width && p.y>=0 && p.y<=box.height) return box
        }
        return null
    }
    function hitAt(pointer,x,y) {
        const child=childAt(pointer,x,y)
        return child ? child.rowItem?.hitAt(pointer,x,y) || null : ownLinks.hit(pointer,x,y)
    }
    function cardItem(id) {
        for (let i=0;i<items.count;i++) {
            const item = items.itemAt(i)
            if (item?.modelData.id === id) return item
        }
        return null
    }
    function port(id,side,target) {
        if (row.depth && id === "#entry") return laneRow.mapToItem(target,width/2,-Theme.space2)
        if (row.depth && id === "#exit") return laneRow.mapToItem(target,width/2,height+Theme.space2)
        const node=cardItem(id)
        if (node && side === "branch-out") return node.mapToItem(target,node.width/2,node.height)
        if (node && side === "branch-in") return node.mapToItem(target,node.width/2,0)
        const item = id === "#entry" ? header : id === "#exit" ? (destPanel.visible ? destPanel : strip) : cardItem(id)
        return item ? item.mapToItem(target,side === "in" ? 0 : item.width,item.height/2) : null
    }
    function offerAt(entry,pointer,x,y) {
        const child=childAt(pointer,x,y)
        if (child) return child.rowItem?.offerAt(entry,pointer,x,y) || null
        const hit=ownLinks.hit(pointer,x,y)
        if (hit) return hit
        const p = pointer.mapToItem(strip,x,y)
        return !row.steps.length && accepts(entry,null) && p.x >= 0 && p.x <= strip.width && p.y >= 0 && p.y <= strip.height
            ? {owner:row.owner.id,after:null} : null
    }
    function revealStep(id,focusCard) {
        const item = cardItem(id)
        if (!item) return
        strip.contentX = Math.max(0,Math.min(item.x,strip.contentWidth-strip.width))
        laneRow.controller.scrollByLane = Object.assign({},laneRow.controller.scrollByLane,{[row.root.id]:strip.contentX})
        if (focusCard) item.forceActiveFocus()
    }
    onHeightChanged: if (controller) ++controller.wireRevision
    onWidthChanged: if (controller) ++controller.wireRevision
    Component.onCompleted: ++controller.wireRevision

    Label {
        visible: !!laneRow.sectionTitle
        text: laneRow.sectionTitle
        color: Theme.textStrong
        font.weight: Font.DemiBold
        font.pixelSize: Theme.fontTitle
    }
    Column {
        width: Math.max(0, laneRow.width - laneRow.leftPadding)
        LaneDestinations {
            id: destinations
            controller: laneRow.controller
            lane: laneRow.lane
        }
        Label {
            width: parent.width
            wrapMode: Text.Wrap
            objectName: "lane-insertion-" + laneRow.row.owner.id
            visible: laneRow.controller.pending === laneRow.row.owner.id || laneRow.controller.refused === laneRow.row.owner.id
            text: laneRow.controller.message
            color: laneRow.controller.refused === laneRow.row.owner.id ? Theme.stateDangerText : Theme.focusRing
        }
        GridLayout {
            id: rowGrid
            width: parent.width
            readonly property bool hasBands: laneRow.row.steps.some(step => step.type === "splitter")
            readonly property bool hasDestinations: laneRow.controller.destinationsOpen && !laneRow.row.depth
            readonly property bool hasSpectrum: laneRow.controller.spectrumOpen === true && !laneRow.row.depth
            readonly property real minimumCanvasWidth: Theme.laneCardWidth+3*Theme.laneCardGap+(hasBands ? strip.sceneCard.chrome : 0)
            readonly property real minimumWideWidth: Theme.laneHeaderWidth+columnSpacing+minimumCanvasWidth
                +(hasDestinations ? 96+columnSpacing : 0)+(hasSpectrum ? Theme.laneSpectrumWidth+columnSpacing : 0)
            columns: width >= minimumWideWidth ? 2+Number(hasDestinations)+Number(hasSpectrum) : 1
            columnSpacing: Theme.graphControlGap
            rowSpacing: 2
            Rectangle {
                id: header
                Layout.preferredWidth: Math.min(Theme.laneHeaderWidth,laneRow.width)
                Layout.fillWidth: parent.columns === 1
                Layout.fillHeight: false
                Layout.alignment: Qt.AlignVCenter
                Layout.preferredHeight: headerContents.implicitHeight + 10
                color: Theme.bgSurface
                radius: Theme.radiusCard
                border.color: Theme.borderStrong
                Rectangle {
                    objectName: "lane-stripe-" + laneRow.row.owner.id
                    x: laneRow.row.depth * Theme.laneIndent
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.margins: 5
                    width: 3
                    radius: Theme.radiusTag
                    visible: !!laneRow.row.role || laneRow.lane.kind !== "source"
                    color: laneRow.row.role ? Theme[laneRow.row.role] : laneRow.lane.kind === "bus" ? Theme.catBusLine : Theme.catOutLine
                }
                Column {
                    id: headerContents
                    x: 8 + laneRow.row.depth * Theme.laneIndent
                    width: parent.width - x - 4
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    Button {
                        objectName: "lane-select-" + laneRow.row.owner.id
                        width: parent.width
                        implicitHeight: 20
                        padding: 0
                        flat: true
                        text: laneRow.row.title
                        contentItem: Text {
                            text: parent.text
                            elide: Text.ElideRight
                            color: Theme.textStrong
                            font.weight: Font.DemiBold
                            font.pixelSize: Theme.fontSmall
                        }
                        onClicked: laneRow.controller.select(laneRow.row, null)
                    }
                    Label {
                        objectName: "lane-subtitle-" + laneRow.row.owner.id
                        width: parent.width
                        elide: Text.ElideRight
                        color: Theme.textMuted
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.fontMonoSmall
                        text: laneRow.row.depth ? laneRow.row.caption :
                            laneRow.lane.kind === "bus" ? qsTr("Bus · %1 %2").arg(laneRow.feeders.length).arg(laneRow.feeders.length === 1 ? qsTr("couloir") : qsTr("couloirs")) :
                            laneRow.source?.inputs?.length ? qsTr("Entrées %1").arg(laneRow.source.inputs.map(p=>p.width===1 ? p.first : p.first+"–"+(p.first+p.width-1)).join(", ")) : qsTr("%1 canaux").arg(laneRow.lane.width ?? "—")
                        ToolTip.visible: subtitleHover.hovered
                        ToolTip.text: text
                        HoverHandler { id: subtitleHover }
                    }
                    Row {
                        width: parent.width
                        spacing: 4
                        Column {
                            id: meters
                            width: Math.max(26, parent.width - switches.width - 4)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 1
                            Repeater {
                                model: laneRow.measurement?.channels?.length || (laneRow.measurement ? 1 : laneRow.lane.width || 0)
                                delegate: Item {
                                    id: track
                                    required property int index
                                    readonly property var level: laneRow.measurement?.channels ? laneRow.measurement.channels[index] : laneRow.measurement
                                    width: meters.width
                                    height: 3
                                    Meter {
                                        objectName: "lane-meter-" + laneRow.row.owner.id + "-" + track.index
                                        width: track.height
                                        height: track.width
                                        anchors.centerIn: parent
                                        rotation: 90
                                        meterModel: ({levels:{source:track.level}})
                                        Accessible.name: qsTr("Canal %1").arg(track.index + 1)
                                    }
                                }
                            }
                            Label {
                                visible: !laneRow.measurement
                                text: qsTr("Non mesuré")
                                font.pixelSize: Theme.fontSmall
                                color: Theme.textSecondary
                            }
                        }
                        Row {
                            id: switches
                            spacing: 3
                            Toggle {
                                visible: laneRow.row.owner.canMute === true
                                width: 23
                                hint: qsTr("Muet")
                                label: qsTr("M")
                                Accessible.name: qsTr("Muet")
                                checked: laneRow.row.owner.mute === true
                                enabled: laneRow.controller.editable
                                onToggled: on => laneRow.controller.monitor(laneRow.row, {mute:on}, false)
                            }
                            Toggle {
                                visible: laneRow.row.owner.canSolo === true
                                width: 23
                                hint: qsTr("Solo")
                                label: qsTr("S")
                                Accessible.name: qsTr("Solo")
                                checked: laneRow.row.owner.solo === true
                                enabled: laneRow.controller.editable
                                onToggled: on => laneRow.controller.monitor(laneRow.row, {solo:on}, false)
                            }
                        }
                    }
                    Flow {
                        width: parent.width
                        spacing: 3
                        visible: laneRow.feeders.length > 0
                        Repeater {
                            model: laneRow.feeders
                            delegate: ActionButton {
                                required property var modelData
                                label: modelData.name
                                Accessible.name: qsTr("Depuis %1").arg(modelData.name)
                                flat: true
                                onClicked: laneRow.controller.revealLane(modelData.id)
                            }
                        }
                    }
                }
            }
            Flickable {
                id: strip
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                readonly property var sceneCard: ({width:cardWidth,height:Theme.laneCardHeight,gap:Theme.laneCardGap,
                    chrome:Theme.laneHeaderWidth+Theme.graphControlGap+2*Theme.space2+Theme.laneCardGap,padding:Theme.space2,leftPad:2*Theme.laneCardGap})
                readonly property real cardAreaWidth: Math.max(cardWidth,contentWidth-Theme.laneCardGap)
                readonly property var scene: Presentation.scene(laneRow.row,laneRow.controller.rows,cardAreaWidth,sceneCard)
                readonly property int canvasColumns: Math.max(1,Math.floor((cardAreaWidth+Theme.laneCardGap)/pitch))
                Layout.preferredHeight: Math.max(scene.height,laneRow.row.depth ? Theme.laneCardHeight+2*Theme.laneCardGap : laneRow.controller.canvasHeight)
                onWidthChanged: if (laneRow.controller) ++laneRow.controller.wireRevision
                onHeightChanged: if (laneRow.controller) ++laneRow.controller.wireRevision
                readonly property bool compact: parent.columns === 1
                readonly property real cardWidth: Theme.laneCardWidth
                readonly property real pitch: cardWidth + Theme.laneCardGap
                contentWidth: Math.max(width,parent.minimumCanvasWidth)
                contentHeight: height
                boundsBehavior: Flickable.StopAtBounds
                clip: true
                ScrollBar.horizontal: ScrollBar { policy: strip.contentWidth > strip.width ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff }
                Rectangle {
                    parent: strip
                    anchors.fill: parent
                    z: -1
                    color: "transparent"
                    radius: Theme.radiusCard
                    border.color: laneRow.row.role ? Theme[laneRow.row.role] : Theme.borderStrong
                }
                LaneCanvasLinks {
                    id: ownLinks
                    objectName: "lane-flow-"+laneRow.row.owner.id
                    parent: laneRow.row.depth && laneRow.parent ? laneRow.parent.parent : laneRow.parent
                    z: -0.5
                    width: parent?.width || 0
                    height: parent?.height || 0
                    controller: laneRow.controller
                    viewport: laneRow.controller.canvasViewport
                    ownerRow: laneRow
                }
                DropArea {
                    id: empty
                    objectName: "lane-empty-" + laneRow.row.owner.id
                    width: strip.width
                    height: strip.height
                    visible: laneRow.row.steps.length === 0
                    keys: ["lane-library"]
                    onEntered: drag => drag.accepted = laneRow.accepts(drag.source, null)
                    onDropped: drop => {
                        if (laneRow.accepts(drop.source, null)) {
                            drop.source.deposit(null, laneRow.row);
                            drop.acceptProposedAction();
                        }
                    }
                    Label {
                        x: Theme.space3
                        anchors.top: parent.top
                        text: qsTr("Passage direct · déposer un traitement")
                        color: parent.containsDrag || laneRow.controller.dropHint?.owner === laneRow.row.owner.id ? Theme.accent : Theme.textSecondary
                    }
                }
                Item {
                    id: cards
                    width: strip.contentWidth
                    height: strip.height
                    Repeater {
                        id: bandItems
                        model: strip.scene.bands
                        delegate: Rectangle {
                            id: bandBox
                            required property var modelData
                            property alias rowItem: bandLoader.item
                            x: modelData.x
                            y: modelData.y
                            width: modelData.width
                            height: modelData.height
                            color: "transparent"
                            radius: Theme.radiusCard
                            Rectangle { anchors.fill: parent; z: -2; color: Theme.bgSurface; radius: Theme.radiusCard }
                            border.color: {
                                const row=laneRow.controller.rows.find(row => row.owner.id === modelData.owner)
                                return row?.role ? Theme[row.role] : Theme.borderStrong
                            }
                            objectName: "lane-container-" + modelData.owner
                            Repeater {
                                model: [0,1]
                                delegate: Rectangle {
                                    required property int modelData
                                    x: (bandBox.width-width)/2
                                    y: modelData ? bandBox.height-height/2 : -height/2
                                    width: Theme.graphPinSize
                                    height: width
                                    radius: width/2
                                    color: bandBox.border.color
                                    border.color: Theme.bgCanvas
                                }
                            }
                            Loader {
                                id: bandLoader
                                anchors.fill: parent
                                anchors.margins: Theme.space2
                                Component.onCompleted: setSource(Qt.resolvedUrl("LaneRow.qml"),{
                                    controller:laneRow.controller,
                                    row:laneRow.controller.rows.find(row => row.owner.id === bandBox.modelData.owner),
                                    sectionTitle:""
                                })
                                onLoaded: ++laneRow.controller.wireRevision
                            }
                        }
                    }
                    Repeater {
                        id: items
                        model: laneRow.row.steps
                        delegate: LaneTreatmentCard {
                            controller: laneRow.controller
                            row: laneRow.row
                            canvas: strip
                        }
                    }
                }

            }

            LaneSpectrum {
                id: spectrum
                objectName: "lane-spectrum-" + laneRow.row.owner.id
                parent: laneRow.row.depth ? headerContents : rowGrid
                visible: laneRow.controller.spectrumOpen === true
                width: laneRow.row.depth ? headerContents.width : Theme.laneSpectrumWidth
                height: laneRow.row.depth ? 2*Theme.controlHeight : Theme.laneCardHeight
                Layout.preferredWidth: Theme.laneSpectrumWidth
                Layout.preferredHeight: Theme.laneCardHeight
                Layout.alignment: Qt.AlignTop
                bands: laneRow.controller.spectra?.[laneRow.row.owner.id] || []
                bandsHz: laneRow.controller.spectrumBandsHz || []
                range: laneRow.row.range
                barColor: laneRow.row.role ? Theme[laneRow.row.role] : Theme.accent
                muted: laneRow.row.owner.mute === true
            }

            Rectangle {
                id: destPanel
                visible: laneRow.controller.destinationsOpen && !laneRow.row.depth
                color: Theme.bgCanvas
                z: 1
                Layout.preferredWidth: Math.min(laneRow.width, 96)
                Layout.preferredHeight: laneRow.row.depth ? Theme.controlHeight : destColumn.implicitHeight
                Layout.fillHeight: false
                Layout.alignment: Qt.AlignVCenter
                Label {
                    visible: laneRow.row.depth > 0
                    anchors.centerIn: parent
                    text: qsTr("Vers la somme")
                    color: laneRow.row.role ? Theme[laneRow.row.role] : Theme.textSecondary
                    font.pixelSize: Theme.fontCaption
                }
                Column {
                    id: destColumn
                    visible: !laneRow.row.depth
                    width: parent.width
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    Repeater {
                        model: (laneRow.lane.destinations || []).slice(0, 2)
                        delegate: Button {
                            required property var modelData
                            required property int index
                            width: destColumn.width
                            id: pill
                            readonly property bool busTarget: laneRow.controller.lanes.find(l => l.id === modelData.laneId)?.kind === "bus"
                            padding: 4
                            implicitHeight: 24
                            flat: true
                            background: Rectangle {
                                Rectangle {
                                    visible: pill.busTarget && !strip.compact
                                    width: 6
                                    height: 2
                                    x: -width
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: Theme.catBusLine
                                }
                                radius: height / 2
                                color: parent.busTarget ? Theme.catBusBg : Theme.catOutBg
                                border.color: parent.busTarget ? Theme.catBusLine : Theme.catOutLine
                            }
                            readonly property var reading: laneRow.controller.readings[laneRow.lane.destinationMeters?.[index]?.target + "/-1"]
                            // Audit V-12 : pastille en lecture seule ; une destination muette est barrée, pas colorée en rouge.
                            Accessible.name: Presentation.destinationName(modelData, laneRow.controller.lanes) + (modelData.mute ? qsTr(" · Muet") : "")
                            contentItem: Text {
                                text: Presentation.destinationName(pill.modelData, laneRow.controller.lanes)
                                elide: Text.ElideRight
                                color: pill.modelData.mute ? Theme.textMuted : Theme.textPrimary
                                font.strikeout: pill.modelData.mute === true
                                font.pixelSize: Theme.fontSmall
                            }
                            ToolTip.visible: hovered
                            ToolTip.text: reading ? Theme.formatValue(reading.peakDb, "dBFS", 0.1) : qsTr("Non mesuré")
                            onClicked: if (modelData.kind === "lane")
                                laneRow.controller.revealLane(modelData.laneId)
                        }
                    }
                    ActionButton {
                        visible: !!laneRow.lane.destinationTargets?.length
                        width: parent.width
                        objectName: "lane-destinations-" + laneRow.lane.id
                        label: laneRow.lane.destinations?.length > 2 ? "+" + (laneRow.lane.destinations.length - 2) : qsTr("Destinations…")
                        onClicked: destinations.open()
                    }
                    ActionButton {
                        objectName: "lane-copy-master-" + laneRow.lane.id
                        visible: laneRow.lane.kind === "output" && laneRow.lane.outputId === "cue"
                        enabled: laneRow.controller.editable && !!laneRow.controller.resources?.output
                        width: parent.width
                        label: qsTr("Copier Master")
                        Accessible.description: qsTr("Copier les réglages de Master vers Cue")
                        ToolTip.visible: hovered
                        ToolTip.text: Accessible.description
                        onClicked: laneRow.controller.resources.output(laneRow.lane.outputId).copyMasterToCue()
                    }
                    ConfirmButton {
                        visible: laneRow.lane.kind === "bus"
                        text: qsTr("Retirer")
                        enabled: laneRow.controller.editable && laneRow.lane.canRemove === true
                        HoverHandler {
                            id: removeHover
                        }
                        ToolTip.visible: removeHover.hovered && !!laneRow.lane.removeReason
                        ToolTip.text: laneRow.lane.removeReason || ""
                        onConfirmed: laneRow.controller.mutate(laneRow.row, laneRow.lane.id, qsTr("Retrait demandé…"), done => laneRow.controller.resources.removeBus(laneRow.lane.id, laneRow.lane.revision, laneRow.controller, done), "removedBus", false)
                    }
                }
            }
        }
    }
}
