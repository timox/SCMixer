import QtQuick.Controls.Basic as Basic
import SCMixer.Theme

Basic.TextField {
    palette.base: Theme.surfaceBase
    palette.text: Theme.textPrimary
    palette.placeholderText: Theme.textSecondary
    palette.highlight: Theme.selection
    palette.highlightedText: Theme.onAccent
    palette.mid: Theme.controlBorder
}
