import SCMixer.Style as Styled
import QtQuick
import SCMixer.Theme

// Champ de valeur : fond en creux, contour borderStrong, chiffres mono alignés à droite, unité incluse.
Styled.TextField {
    id: field
    property string unit: ""
    implicitHeight: Theme.compactHeight
    leftPadding: Theme.space2
    rightPadding: Theme.space2 + (unit !== "" ? unitLabel.implicitWidth + Theme.space1 : 0)
    topPadding: 0
    bottomPadding: 0
    horizontalAlignment: TextInput.AlignRight
    verticalAlignment: TextInput.AlignVCenter
    font.family: Theme.fontMono
    font.pixelSize: Theme.fontMonoNormal
    Accessible.description: unit

    background: Rectangle {
        radius: Theme.radiusSmall
        color: Theme.bgInset
        border.width: field.activeFocus ? Theme.focusRingWidth : 1
        border.color: field.activeFocus ? Theme.focusRing : Theme.borderStrong
    }
    Text {
        id: unitLabel
        visible: field.unit !== ""
        anchors.right: parent.right
        anchors.rightMargin: Theme.space2
        anchors.verticalCenter: parent.verticalCenter
        text: field.unit
        color: Theme.textSecondary
        font: field.font
    }
}
