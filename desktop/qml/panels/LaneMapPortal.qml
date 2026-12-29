pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"
import "LanePresentation.js" as Presentation

// Renvoi d'une carte de couloir (Couloirs § 10.2) : la source à gauche, un couloir qui arrive, un envoi
// vers un autre couloir ou les sorties physiques à droite. Un renvoi vers un couloir est cliquable :
// il cadre ce couloir sur la carte. Clic droit : menu de l'envoi.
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
        physical: [qsTr("SORTIE"), Theme.catOut, Theme.catOutBg],
        exit: [qsTr("SORTIE"), Theme.catOut, Theme.catOutBg],
        disconnected: [qsTr("ROUTAGE"), Theme.textSecondary, Theme.bgSubtle]
    })[node.kind] || [node.kind, Theme.textSecondary, Theme.bgSubtle]
    readonly property string direction: node.kind === "send" ? qsTr("Vers") : qsTr("Depuis")
    readonly property color linkLine: tag[1] === Theme.catBus ? Theme.catBusLine
        : tag[1] === Theme.catSource ? Theme.catSourceLine : Theme.catOutLine
    readonly property string title: node.kind === "physical" ? qsTr("Sorties physiques") : node.kind === "disconnected" ? qsTr("Non raccordé") : node.name || ""
    readonly property bool sending: node.kind === "send"
    readonly property bool arriving: node.kind === "arrival"
    readonly property string level: node.mute ? qsTr("Muet") : Theme.formatValue(node.levelDb ?? 0, "dB", 0.1)
    readonly property string pathLabel: {
        const sender = sending ? lane?.kind : node.senderKind
        const destination = sending ? node.targetKind : lane?.kind
        if (sender === "source" && destination === "output")
            return sending ? qsTr("Mix stéréo · 1:1, 2:2") : "1:1, 2:2"
        const pairs = Presentation.formatPairs(node.channelMap) || qsTr("Canaux non précisés")
        return sending && sender === "source" ? qsTr("Avant Mix · %1").arg(pairs) : pairs
    }
    readonly property string subtitle: {
        if (node.kind === "source") {
            const sources = view.sourceModel
            const index = sources ? sources.indexOf(lane?.sourceId) : -1
            const inputs = index >= 0 ? sources.get(index)?.inputs : null
            return inputs?.length ? qsTr("Entrées %1").arg(inputs.map(p => p.width === 1 ? p.first : p.first + "–" + (p.first + p.width - 1)).join(", "))
                                  : qsTr("%1 canaux").arg(lane?.width ?? "—")
        }
        if (navigable) return pathLabel
        if (node.kind === "entry") return qsTr("aucun couloir n’arrive")
        if (node.kind === "exit") return node.firstChannel === undefined ? qsTr("%1 canaux").arg(node.width) : qsTr("Canaux %1").arg(view.channelRange(node.firstChannel, node.width))
        if (node.kind === "disconnected") return qsTr("Choisir une destination…")
        return view.destinationsText(node.destinations)
    }
    readonly property var measurement: node.kind === "source" ? view.readings[lane?.id + "/-1"] : null
    objectName: "lane-portal-" + node.id
    hoverEnabled: true
    Accessible.name: navigable ? qsTr("%1 %2 · %3 · %4").arg(direction).arg(title).arg(tag[0]).arg(subtitle + " · " + level) : title + " · " + subtitle
    Accessible.description: navigable ? qsTr("Régler cet envoi. Utilisez la flèche pour cadrer le couloir.") : ""
    onClicked: {
        if (navigable) view.editDestinations(sending ? node.owner : node.lane, sending ? node.target : node.owner)
        else if (node.kind === "disconnected" && view.editable) view.editDestinations(node.owner)
    }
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
        radius: portal.sending ? 0 : Theme.radiusCard
        Rectangle {
            visible: portal.sending
            x: Theme.space2
            width: parent.width - 2 * x
            height: 1
            color: Theme.borderStrong
        }
        color: portal.sending ? (portal.hovered ? Theme.bgRaised : "transparent") : portal.navigable ? portal.tag[2] : Theme.bgSurface
        border.color: portal.lit || portal.visualFocus ? Theme.accent
            : portal.sending ? "transparent" : portal.navigable ? (portal.hovered ? portal.tag[1] : portal.linkLine) : Theme.borderStrong
        border.width: portal.lit || portal.visualFocus ? Theme.focusRingWidth : 1
        opacity: portal.node.mute && !portal.visualFocus ? Theme.bypassedOpacity : 1
    }
    contentItem: Column {
        leftPadding: Theme.space3
        rightPadding: Theme.space3
        topPadding: Theme.space2
        spacing: Theme.space1
        Row {
            spacing: Theme.space2
            width: portal.width - 2 * Theme.space3
            Rectangle {
                AbstractButton {
                    id: navigate
                    objectName: "lane-go-" + portal.node.id
                    visible: portal.navigable
                    anchors.centerIn: parent
                    width: parent.width
                    height: Math.max(parent.height, 24)
                    Accessible.name: qsTr("Cadrer %1").arg(portal.title)
                    onClicked: portal.view.openLane(portal.target)
                    background: Rectangle {
                        color: "transparent"
                        border.color: navigate.visualFocus ? Theme.focusRing : "transparent"
                        border.width: Theme.focusRingWidth
                    }
                }
                width: tagText.implicitWidth + 2 * Theme.space1
                height: tagText.implicitHeight
                radius: Theme.radiusTag
                color: portal.navigable ? Theme.bgInset : portal.tag[2]
                anchors.verticalCenter: parent.verticalCenter
                Text {
                    id: tagText
                    anchors.centerIn: parent
                    text: portal.navigable ? (portal.node.kind === "send" ? qsTr("→ Vers") : qsTr("Depuis →")) : portal.tag[0]
                    color: portal.tag[1]
                    font.family: portal.navigable ? Theme.fontSans : Theme.fontMono
                    font.weight: portal.navigable ? Font.DemiBold : Font.Normal
                    font.pixelSize: portal.navigable ? Theme.fontCaption : Theme.fontMonoTiny
                }
            }
            Text {
                width: parent.width - tagText.implicitWidth - 2 * Theme.space1 - Theme.space2 - (sendLevel.visible ? sendLevel.implicitWidth + Theme.space2 : 0)
                text: portal.title
                elide: Text.ElideRight
                color: Theme.textStrong
                font.weight: Font.DemiBold
                font.pixelSize: portal.navigable ? Theme.fontSmall : Theme.fontCaption
            }
            Text {
                id: sendLevel
                visible: portal.sending
                text: portal.level
                color: portal.node.mute ? Theme.stateDangerText : Theme.textSecondary
                font.family: Theme.fontMono
                font.pixelSize: Theme.fontMonoSmall
                anchors.verticalCenter: parent.verticalCenter
            }
        }
        Row {
            spacing: Theme.space2
            width: portal.width - 2 * Theme.space3
            Text {
                width: parent.width - (arrivalLevel.visible ? arrivalLevel.implicitWidth + Theme.space2 : 0)
                text: portal.subtitle
                elide: Text.ElideMiddle
                color: portal.navigable ? Theme.textSecondary : Theme.textMuted
                font.family: Theme.fontMono
                font.pixelSize: Theme.fontMonoSmall
            }
            Text {
                id: arrivalLevel
                visible: portal.arriving
                text: portal.level
                color: portal.node.mute ? Theme.stateDangerText : Theme.textSecondary
                font.family: Theme.fontMono
                font.pixelSize: Theme.fontMonoSmall
            }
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
    ToolTip.visible: (hovered || visualFocus) && navigable
    ToolTip.text: Accessible.name + "\n" + Accessible.description
}
