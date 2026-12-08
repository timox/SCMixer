import QtQuick
import QtQuick.Controls.Basic
import SCMixer.Theme

ToolButton {
    id: control
    hoverEnabled: true
    implicitHeight: 32
    horizontalPadding: 8

    contentItem: Label {
        text: control.text
        font: control.font
        color: control.hovered || control.visualFocus ? Theme.textPrimary : Theme.textSecondary
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
    }
    background: Rectangle {
        radius: Theme.radiusControl
        color: control.down ? Theme.borderStrong : control.hovered || control.visualFocus ? Theme.bgRaised : "transparent"
        border.width: control.visualFocus ? 1 : 0
        border.color: Theme.accent
    }
}
