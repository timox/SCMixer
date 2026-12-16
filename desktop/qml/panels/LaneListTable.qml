pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"
import "LanePresentation.js" as Presentation

// Présentation « Liste » (design system, Couloirs § 10.7) : un tableau, une ligne par couloir, rangé par
// Sources / Bus / Sorties. Pas de graphe : le graphe appartient aux cartes. Double-clic : ouvrir la carte ;
// clic droit : menu du couloir ; « Dans la liste » : masquer ou remettre le couloir (sans effet sur le son).
Rectangle {
    id: table
    required property var view
    objectName: "lane-list-table"
    color: Theme.bgPanel
    radius: Theme.radiusSmall
    border.color: Theme.borderStrong
    clip: true
    readonly property var columns: [Theme.laneListColumnName, Theme.laneListColumnType, Theme.laneListColumnInputs,
                                    Theme.laneListColumnSteps, Theme.laneListColumnDestinations, Theme.laneListColumnMonitor]
    readonly property var entries: {
        const result = []
        const lanes = view.lanes.filter(l => l.kind !== "band")
        for (const kind of ["source", "bus", "output"]) {
            const group = lanes.filter(l => l.kind === kind)
            if (!group.length) continue
            result.push({title: ({source: qsTr("Sources"), bus: qsTr("Bus"), output: qsTr("Sorties")})[kind] + " · " + group.length})
            for (const lane of group) result.push({lane})
        }
        return result
    }
    component Cell: Text {
        Layout.alignment: Qt.AlignVCenter
        elide: Text.ElideRight
        color: Theme.textMuted
        font.family: Theme.fontMono
        font.pixelSize: Theme.fontMonoTiny
    }
    ColumnLayout {
        anchors.fill: parent
        spacing: 0
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: Theme.controlHeight
            color: Theme.bgSurface
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Theme.space3
                anchors.rightMargin: Theme.space3
                spacing: Theme.space3
                Repeater {
                    model: [qsTr("Couloir"), qsTr("Type"), qsTr("Entrées"), qsTr("Étapes"), qsTr("Destinations"), qsTr("M S"), qsTr("Dans la liste")]
                    delegate: Text {
                        required property string modelData
                        required property int index
                        Layout.preferredWidth: table.columns[index] ?? -1
                        Layout.fillWidth: index === 6
                        text: modelData
                        color: Theme.textMuted
                        font.pixelSize: Theme.fontMonoTiny
                        font.capitalization: Font.AllUppercase
                    }
                }
            }
        }
        ListView {
            id: list
            objectName: "lane-list-rows"
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: Styled.ScrollBar {}
            model: table.view.tableMode ? table.entries : []
            delegate: Rectangle {
                id: line
                required property var modelData
                readonly property var lane: modelData.lane ?? null
                readonly property bool listed: !lane || !table.view.listHidden[lane.id]
                readonly property var counts: lane ? table.view.stepCounts(lane.id) : null
                objectName: lane ? "lane-list-" + lane.id : ""
                width: ListView.view.width
                height: lane ? Theme.controlHeight + Theme.space2 : Theme.controlHeight - Theme.space1
                color: !lane ? Theme.bgInset : lane.id === table.view.currentLane ? Theme.accentFaint : rowHover.hovered ? Theme.bgHover : "transparent"
                Rectangle { width: parent.width; height: 1; color: Theme.borderHairline }
                HoverHandler { id: rowHover }
                // MouseArea plutôt que TapHandler : le double-clic suit l'événement du système (réglage de
                // l'utilisateur, événements synthétiques) au lieu d'être déduit de l'écart entre deux clics.
                MouseArea {
                    anchors.fill: parent
                    enabled: !!line.lane
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onClicked: mouse => {
                        if (mouse.button === Qt.RightButton)
                            table.view.menuHost?.openLane(line.lane.id, line, Qt.point(mouse.x, mouse.y))
                        else
                            table.view.selectLaneOnly(line.lane.id)
                    }
                    onDoubleClicked: mouse => {
                        if (mouse.button === Qt.LeftButton)
                            table.view.openLane(line.lane.id)
                    }
                }
                Text {
                    visible: !line.lane
                    x: Theme.space3
                    anchors.verticalCenter: parent.verticalCenter
                    text: line.modelData.title ?? ""
                    color: Theme.textMuted
                    font.pixelSize: Theme.fontMonoTiny
                    font.capitalization: Font.AllUppercase
                }
                RowLayout {
                    visible: !!line.lane
                    anchors.fill: parent
                    anchors.leftMargin: Theme.space3
                    anchors.rightMargin: Theme.space3
                    spacing: Theme.space3
                    Text {
                        Layout.preferredWidth: table.columns[0]
                        text: line.lane?.name ?? ""
                        elide: Text.ElideRight
                        color: line.listed ? Theme.textStrong : Theme.textDisabled
                        font.weight: line.listed ? Font.DemiBold : Font.Normal
                        font.pixelSize: Theme.fontCaption
                    }
                    Item {
                        Layout.preferredWidth: table.columns[1]
                        implicitHeight: typeBadge.implicitHeight
                        LaneKindBadge {
                            id: typeBadge
                            kind: line.lane?.kind ?? ""
                        }
                    }
                    Cell {
                        Layout.preferredWidth: table.columns[2]
                        text: line.lane ? table.view.inputsText(line.lane.id) : ""
                    }
                    Row {
                        Layout.preferredWidth: table.columns[3]
                        spacing: Theme.space1
                        Text {
                            text: line.counts ? qsTr("%1 actives").arg(line.counts.active) : ""
                            color: Theme.ok
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.fontMonoTiny
                        }
                        Text {
                            visible: (line.counts?.bypassed ?? 0) > 0
                            text: "· " + qsTr("%1 contournées").arg(line.counts?.bypassed ?? 0)
                            color: Theme.bypass
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.fontMonoTiny
                        }
                    }
                    Row {
                        Layout.preferredWidth: table.columns[4]
                        spacing: Theme.space1
                        clip: true
                        Repeater {
                            model: line.lane ? (line.lane.destinations || []) : []
                            delegate: Rectangle {
                                id: chip
                                required property var modelData
                                readonly property bool bus: modelData.kind === "lane" && table.view.lanes.find(l => l.id === modelData.laneId)?.kind === "bus"
                                height: Theme.laneMapBandTabHeight
                                width: chipText.implicitWidth + 2 * Theme.space2
                                radius: height / 2
                                color: bus ? Theme.catBusBg : Theme.catOutBg
                                opacity: modelData.mute ? Theme.bypassedOpacity : 1
                                Text {
                                    id: chipText
                                    anchors.centerIn: parent
                                    text: chip.modelData.kind === "physical" ? table.view.destinationsText([chip.modelData]) : Presentation.destinationName(chip.modelData, table.view.lanes)
                                    color: chip.bus ? Theme.catBus : Theme.catOut
                                    font.pixelSize: Theme.fontSmall
                                }
                            }
                        }
                    }
                    Row {
                        Layout.preferredWidth: table.columns[5]
                        spacing: Theme.space1
                        Toggle {
                            visible: line.lane?.canMute === true
                            width: Theme.laneMapGroupHeaderHeight - Theme.space2
                            hint: qsTr("Muet")
                            label: qsTr("M")
                            Accessible.name: qsTr("Muet %1").arg(line.lane?.name ?? "")
                            checked: line.lane?.mute === true
                            enabled: table.view.editable
                            onColor: Theme.mute
                            onToggled: on => table.view.monitor(table.view.rowOf(line.lane.id), {mute: on}, false)
                        }
                        Toggle {
                            visible: line.lane?.canSolo === true
                            width: Theme.laneMapGroupHeaderHeight - Theme.space2
                            hint: qsTr("Solo")
                            label: qsTr("S")
                            Accessible.name: qsTr("Solo %1").arg(line.lane?.name ?? "")
                            checked: line.lane?.solo === true
                            enabled: table.view.editable
                            onToggled: on => table.view.monitor(table.view.rowOf(line.lane.id), {solo: on}, false)
                        }
                    }
                    AbstractButton {
                        objectName: line.lane ? "lane-list-listed-" + line.lane.id : ""
                        Layout.fillWidth: true
                        Accessible.name: line.listed ? qsTr("Masquer %1 de la liste").arg(line.lane?.name ?? "") : qsTr("Remettre %1 dans la liste").arg(line.lane?.name ?? "")
                        onClicked: table.view.setListHidden(line.lane.id, line.listed)
                        contentItem: Text {
                            text: line.listed ? qsTr("affiché") : qsTr("masqué de la liste")
                            color: line.listed ? Theme.textSecondary : Theme.textDisabled
                            font.pixelSize: Theme.fontSmall
                        }
                    }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.margins: Theme.space2
            spacing: Theme.space2
            ActionButton {
                objectName: "lane-list-open"
                variant: "primary"
                enabled: !!table.view.currentLane
                text: qsTr("Ouvrir la carte de %1").arg(table.view.lanes.find(l => l.id === table.view.currentLane)?.name ?? "…")
                onClicked: table.view.openLane(table.view.currentLane)
            }
            ActionButton {
                enabled: !!table.view.currentLane
                text: qsTr("Ouvrir l’enchaînement")
                onClicked: table.view.openChainFrom(table.view.currentLane)
            }
            Item { Layout.fillWidth: true }
            Label {
                text: qsTr("Double-clic : ouvrir la carte · clic droit : actions")
                color: Theme.textMuted
                font.pixelSize: Theme.fontSmall
            }
        }
    }
}
