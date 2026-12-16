pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"

// Renvoi d'une carte de couloir (Couloirs § 10.2) : la source à gauche, un couloir qui arrive, un envoi
// vers un autre couloir ou les sorties physiques à droite. Un renvoi vers un couloir est cliquable :
// il ouvre la carte de ce couloir (↗). Clic droit : menu de l'envoi.
AbstractButton {
    id: portal
    required property var view
    required property var node
    required property var lane
    property bool lit: false
    signal menuRequested(var item, point position)
    signal dragMoved(point delta)
    signal dragEnded(bool commit)
    readonly property string target: node.kind === "send" ? node.target : node.kind === "arrival" ? node.lane : ""
    readonly property bool navigable: target !== ""
    readonly property var tag: ({
        source: [qsTr("ENTRÉE"), Theme.catSource, Theme.catSourceBg],
        arrival: node.senderKind === "bus" ? [qsTr("TRANSIT"), Theme.catBus, Theme.catBusBg] : [qsTr("ENTRÉE"), Theme.catSource, Theme.catSourceBg],
        entry: lane?.kind === "output" ? [qsTr("SORTIE"), Theme.catOut, Theme.catOutBg] : [qsTr("TRANSIT"), Theme.catBus, Theme.catBusBg],
        send: node.targetKind === "bus" ? [qsTr("TRANSIT"), Theme.catBus, Theme.catBusBg] : [qsTr("SORTIE"), Theme.catOut, Theme.catOutBg],
        physical: [qsTr("SORTIE"), Theme.catOut, Theme.catOutBg]
    })[node.kind] || [node.kind, Theme.textSecondary, Theme.bgSubtle]
    readonly property string title: node.kind === "physical" ? qsTr("Sorties physiques") : node.name || ""
    readonly property string subtitle: {
        if (node.kind === "source") {
            const sources = view.sourceModel
            const index = sources ? sources.indexOf(lane?.sourceId) : -1
            const inputs = index >= 0 ? sources.get(index)?.inputs : null
            return inputs?.length ? qsTr("Entrées %1").arg(inputs.map(p => p.width === 1 ? p.first : p.first + "–" + (p.first + p.width - 1)).join(", "))
                                  : qsTr("%1 canaux").arg(lane?.width ?? "—")
        }
        if (node.kind === "arrival") return view.receivedText(node.lane) + " · " + qsTr("envoi %1").arg(Theme.formatValue(node.levelDb, "dB", 0.1))
        if (node.kind === "send") return view.receivedText(node.target)
        if (node.kind === "entry") return qsTr("aucun couloir n’arrive")
        return view.destinationsText(node.destinations)
    }
    readonly property var measurement: node.kind === "source" ? view.readings[lane?.id + "/-1"] : null
    objectName: "lane-portal-" + node.id
    hoverEnabled: true
    Accessible.name: navigable ? qsTr("%1 · ouvrir sa carte").arg(title) : title + " · " + subtitle
    onClicked: if (navigable) view.openLane(target)
    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: eventPoint => portal.menuRequested(portal, eventPoint.position)
    }
    Keys.onMenuPressed: portal.menuRequested(portal, Qt.point(portal.width / 2, portal.height / 2))
    DragHandler {
        id: drag
        target: null
        onActiveChanged: if (!active) portal.dragEnded(true)
        onActiveTranslationChanged: if (active) portal.dragMoved(Qt.point(centroid.scenePosition.x - centroid.scenePressPosition.x,
                                                                         centroid.scenePosition.y - centroid.scenePressPosition.y))
    }
    background: Rectangle {
        radius: Theme.radiusCard
        color: portal.hovered && portal.navigable ? Theme.bgHover : Theme.bgSurface
        border.color: portal.lit || portal.visualFocus ? Theme.accent : Theme.borderStrong
        border.width: portal.lit || portal.visualFocus ? Theme.focusRingWidth : 1
        opacity: portal.node.mute ? Theme.bypassedOpacity : 1
    }
    contentItem: Column {
        leftPadding: Theme.space3
        rightPadding: Theme.space3
        topPadding: Theme.space2
        spacing: Theme.space1
        opacity: portal.node.mute ? Theme.bypassedOpacity : 1
        Row {
            spacing: Theme.space2
            width: portal.width - 2 * Theme.space3
            Rectangle {
                width: tagText.implicitWidth + 2 * Theme.space1
                height: tagText.implicitHeight
                radius: Theme.radiusTag
                color: portal.tag[2]
                anchors.verticalCenter: parent.verticalCenter
                Text {
                    id: tagText
                    anchors.centerIn: parent
                    text: portal.tag[0]
                    color: portal.tag[1]
                    font.family: Theme.fontMono
                    font.pixelSize: Theme.fontMonoTiny
                }
            }
            Text {
                width: parent.width - tagText.implicitWidth - 2 * Theme.space1 - Theme.space2 - (muteText.visible ? muteText.implicitWidth + Theme.space2 : 0)
                text: portal.title
                elide: Text.ElideRight
                color: Theme.textStrong
                font.weight: Font.DemiBold
                font.pixelSize: Theme.fontCaption
            }
            Text {
                id: muteText
                visible: portal.node.mute === true
                text: qsTr("muet")
                color: Theme.stateDangerText
                font.family: Theme.fontMono
                font.pixelSize: Theme.fontMonoTiny
                anchors.verticalCenter: parent.verticalCenter
            }
        }
        Text {
            width: portal.width - 2 * Theme.space3
            text: portal.subtitle + (portal.navigable ? "  ↗" : "")
            elide: Text.ElideMiddle
            color: Theme.textMuted
            font.family: Theme.fontMono
            font.pixelSize: Theme.fontMonoTiny
        }
        Item {
            visible: portal.node.kind === "source"
            width: portal.width - 2 * Theme.space3
            height: Theme.space1
            Meter {
                width: parent.height
                height: parent.width
                anchors.centerIn: parent
                rotation: 90
                meterModel: ({levels: {source: portal.measurement}})
                Accessible.name: qsTr("Niveau de %1").arg(portal.title)
            }
        }
    }
    ToolTip.visible: hovered && navigable
    ToolTip.text: qsTr("Ouvrir la carte de %1 · clic droit : actions").arg(title)
}
