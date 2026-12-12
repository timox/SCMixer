import QtQuick
import QtQuick.Controls.Basic
import SCMixer.Theme

// Entrée d'un menu de la carte : action courante surlignée au survol, action impossible grisée avec sa
// raison en clair (note), valeur ou raccourci à droite (detail).
MenuItem {
    id: item
    property string note: ""
    property string detail: ""
    property bool danger: false
    implicitHeight: Theme.controlHeight
    // Une entrée invisible ne laisse pas de trou dans le menu.
    height: visible ? implicitHeight : 0
    leftPadding: Theme.space3
    rightPadding: Theme.space3
    contentItem: Row {
        spacing: Theme.space2
        Text {
            text: item.checkable ? (item.checked ? "✓" : "") : ""
            width: item.checkable ? Theme.space4 : 0
            color: Theme.accent
            font.pixelSize: Theme.fontCaption
            anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            text: item.text + (item.note ? " — " + item.note : "")
            color: !item.enabled ? Theme.textDisabled : item.danger ? Theme.stateDangerText : item.highlighted ? Theme.textStrong : Theme.textPrimary
            font.pixelSize: Theme.fontCaption
            anchors.verticalCenter: parent.verticalCenter
        }
    }
    arrow: Text {
        x: item.width - width - item.rightPadding
        anchors.verticalCenter: parent.verticalCenter
        visible: !!item.subMenu || item.detail !== ""
        text: item.subMenu ? "▸" : item.detail
        color: Theme.textMuted
        font.family: Theme.fontMono
        font.pixelSize: Theme.fontMonoTiny
    }
    indicator: Item {}
    background: Rectangle {
        implicitWidth: Theme.laneMapMenuWidth
        radius: Theme.radiusTag
        color: item.highlighted && item.enabled ? Theme.accentFaint : "transparent"
    }
}
