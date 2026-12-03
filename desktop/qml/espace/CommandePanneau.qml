import QtQuick
import QtQuick.Controls.Basic
import "../controls/Theme.js" as Theme

ToolButton {
    id: control
    hoverEnabled: true
    implicitHeight: 32
    horizontalPadding: 8

    contentItem: Label {
        text: control.text
        font: control.font
        color: control.hovered || control.visualFocus ? Theme.text : Theme.dim
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
    }
    background: Rectangle {
        radius: 3
        color: control.down ? Theme.line : control.hovered || control.visualFocus ? Theme.panel2 : "transparent"
        border.width: control.visualFocus ? 1 : 0
        border.color: Theme.accent
    }
}
