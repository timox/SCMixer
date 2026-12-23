pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import SCMixer.Theme

// Répartiteur ou somme sur la carte : barre verticale qui couvre les rangées de ses bandes, une poignée par
// bande à hauteur de sa rangée (LaneMap.blockLayout). Clic : inspecteur ; clic droit : menu de l'étape.
AbstractButton {
    id: bar
    required property var view
    required property var node
    required property var row
    signal menuRequested(var item, point position)
    signal dragMoved(point delta)
    signal dragEnded(bool commit)
    readonly property var step: node.step
    readonly property bool chosen: view.selectedStep === step.id
    objectName: "lane-bar-" + step.id
    opacity: node.bypassed ? Theme.bypassedOpacity : 1
    Accessible.role: Accessible.Button
    Accessible.name: view.title(row?.lane, step)
    onClicked: if (row) view.openSheet(row, step)
    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: eventPoint => bar.menuRequested(bar, eventPoint.position)
    }
    Keys.onMenuPressed: bar.menuRequested(bar, Qt.point(bar.width / 2, bar.height / 2))
    DragHandler {
        target: null
        onActiveChanged: if (!active) bar.dragEnded(true)
        onActiveTranslationChanged: if (active) bar.dragMoved(Qt.point(centroid.scenePosition.x - centroid.scenePressPosition.x,
                                                                      centroid.scenePosition.y - centroid.scenePressPosition.y))
    }
    ToolTip.visible: hovered
    ToolTip.text: Accessible.name
    background: Rectangle {
        radius: Theme.radiusTag
        color: bar.chosen ? Theme.bgRaised : Theme.catBusBg
        border.color: bar.chosen || bar.visualFocus ? Theme.focusRing : Theme.catBusLine
        border.width: bar.chosen || bar.visualFocus ? Theme.focusRingWidth : 1
    }
    contentItem: Item {
        clip: true
        Text {
            anchors.centerIn: parent
            width: bar.height - 2 * Theme.space2
            rotation: -90
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: bar.Accessible.name
            color: Theme.catBus
            font.pixelSize: Theme.fontCaption
        }
    }
}
