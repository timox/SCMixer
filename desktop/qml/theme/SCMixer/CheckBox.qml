import QtQuick
import QtQuick.Controls.Basic as Basic
import SCMixer.Theme

// Case à cocher (audit M-7) : case de 16 px en creux, cochée en accent ; texte en palette.windowText.
Basic.CheckBox {
    id: control
    hoverEnabled: true
    spacing: Theme.space2
    padding: Theme.space1
    font.pixelSize: Theme.fontNormal
    palette.windowText: Theme.textPrimary
    Accessible.name: text

    indicator: Rectangle {
        implicitWidth: Theme.checkBoxSize
        implicitHeight: Theme.checkBoxSize
        x: control.leftPadding
        y: control.topPadding + (control.availableHeight - height) / 2
        radius: Theme.radiusTag
        color: control.checked ? Theme.accent : Theme.bgInset
        border.width: control.visualFocus ? Theme.focusRingWidth : 1
        border.color: control.visualFocus ? (control.checked ? Theme.textStrong : Theme.focusRing)
                    : control.checked ? Theme.accent
                    : control.hovered ? Theme.textSecondary : Theme.controlBorder
        Text {
            anchors.centerIn: parent
            visible: control.checked
            text: "✓"
            color: Theme.onAccent
            font.pixelSize: Theme.fontSmall
            font.weight: Font.DemiBold
        }
    }
    contentItem: Text {
        leftPadding: control.indicator.width + control.spacing
        text: control.text
        font: control.font
        color: control.palette.windowText
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }
}
