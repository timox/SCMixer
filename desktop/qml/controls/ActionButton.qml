import QtQuick
import QtQuick.Controls.Basic
import SCMixer.Theme

Button {
    id: button
    property alias label: button.text
    Accessible.name: text
    Accessible.role: Accessible.Button
    hoverEnabled: true
    implicitWidth: caption.implicitWidth + 18
    implicitHeight: 24
    opacity: enabled ? 1 : 0.5
    padding: 0

    contentItem: Text {
        id: caption
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        text: button.text
        color: button.checked ? Theme.onAccent : Theme.textPrimary
        font.pixelSize: Theme.fontSmall
    }
    background: Rectangle {
        radius: Theme.radiusControl
        color: button.checked ? Theme.accent : button.down ? Theme.bgRaised : "transparent"
        border.width: button.visualFocus ? 2 : 1
        border.color: button.visualFocus || (button.hovered && button.enabled) ? Theme.accent : Theme.controlBorder
    }
}
