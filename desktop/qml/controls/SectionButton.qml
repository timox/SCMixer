import QtQuick
import QtQuick.Controls
import SCMixer.Theme

Button {
    id: button
    property string title: ""
    property bool expanded: false
    property color titleColor: Theme.textStrong

    palette.button: Theme.bgRaised
    palette.buttonText: titleColor
    text: expanded ? qsTr("▾ %1").arg(title) : qsTr("▸ %1").arg(title)
    Accessible.name: title
    Accessible.description: expanded ? qsTr("Panneau ouvert") : qsTr("Panneau replié")
    leftPadding: 8
    contentItem: Text {
        text: button.text
        color: button.titleColor
        font.pixelSize: Theme.fontNormal
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }
    background: Rectangle {
        radius: Theme.radiusControl
        implicitHeight: 28
        color: button.hovered || button.expanded ? Theme.bgRaised : Theme.bgSurface
        border.color: button.visualFocus ? Theme.accent : "transparent"
    }
}
