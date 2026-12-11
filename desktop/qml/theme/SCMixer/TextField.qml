import QtQuick
import QtQuick.Controls.Basic as Basic
import SCMixer.Theme

// Champ texte : fond en creux, contour controlBorder (3:1), rayon du thème, focus visible de 2 px.
Basic.TextField {
    id: control
    palette.base: Theme.bgInset
    palette.text: Theme.textPrimary
    palette.placeholderText: Theme.textSecondary
    palette.highlight: Theme.selection
    palette.highlightedText: Theme.onAccent
    palette.mid: Theme.controlBorder
    background: Rectangle {
        implicitWidth: Theme.fieldWidth
        implicitHeight: Theme.controlHeight
        radius: Theme.radiusControl
        color: control.palette.base
        border.width: control.activeFocus ? Theme.focusRingWidth : 1
        border.color: control.activeFocus ? Theme.focusRing : control.palette.mid
    }
}
