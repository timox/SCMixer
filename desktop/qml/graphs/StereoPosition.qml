import QtQuick
import SCMixer.Theme

// Position stéréo : barre gauche–droite, repère de balance (position 0..1), largeur de répartition
// avant balance (centre et écartement normalisés, pour 3 canaux et plus) et niveau (0..1).
Item {
    id: view
    property real position: 0.5
    property real spread: -1
    property real spreadCenter: 0.5
    property real level: 1
    property real previewPosition: -1
    property bool active: true

    implicitWidth: 360
    implicitHeight: 90
    opacity: active ? 1 : 0.45

    Text { x: 0; y: 0; text: qsTr("Gauche"); color: Theme.textSecondary; font.pixelSize: Theme.fontSmall }
    Text { anchors.horizontalCenter: parent.horizontalCenter; y: 0; text: qsTr("Centre"); color: Theme.textSecondary; font.pixelSize: Theme.fontSmall }
    Text { anchors.right: parent.right; y: 0; text: qsTr("Droite"); color: Theme.textSecondary; font.pixelSize: Theme.fontSmall }
    Rectangle {
        id: track
        x: 0; y: 20
        width: parent.width
        height: 24
        radius: Theme.radiusSmall
        color: Theme.bgInset
        border.color: Theme.borderStrong
        Rectangle { x: parent.width / 2 - 1; width: 2; height: parent.height; color: Theme.borderStrong }
        Rectangle {
            objectName: "stereo-spread"
            visible: view.spread >= 0
            x: Math.max(0, view.spreadCenter - view.spread / 2) * track.width
            width: Math.max(0, Math.min(1, view.spreadCenter + view.spread / 2) * track.width - x)
            height: parent.height
            radius: Theme.radiusSmall
            color: Theme.bandHighFaint
        }
        Rectangle {
            visible: view.previewPosition >= 0
            x: view.previewPosition * (track.width - width)
            width: 2; height: parent.height
            color: Theme.preview
            opacity: 0.8
        }
        Rectangle {
            objectName: "stereo-marker"
            x: view.position * (track.width - width)
            width: 6; height: parent.height
            radius: Theme.radiusTag
            color: Theme.accent
        }
    }
    Text { y: 50; text: "Niveau"; color: Theme.textSecondary; font.pixelSize: Theme.fontSmall }
    Rectangle {
        x: 50; y: 52
        width: parent.width - 50
        height: 10
        radius: Theme.radiusSmall
        color: Theme.bgInset
        Rectangle { width: parent.width * Math.max(0, Math.min(1, view.level)); height: parent.height; radius: Theme.radiusSmall; color: Theme.ok }
    }
    Text {
        visible: view.spread >= 0
        y: 72
        text: qsTr("Zone bleue · répartition avant balance")
        color: Theme.textSecondary
        font.pixelSize: Theme.fontSmall
    }
}
