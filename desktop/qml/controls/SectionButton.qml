import QtQuick
import QtQuick.Controls
import "Theme.js" as Theme

Button {
    id: button
    property string title: ""
    property bool expanded: false
    property color titleColor: Theme.title

    palette.button: Theme.panel2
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
        radius: 3
        implicitHeight: 28
        color: button.hovered || button.expanded ? Theme.panel2 : Theme.panel
        border.color: button.visualFocus ? Theme.accent : "transparent"
    }
}
