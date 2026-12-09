import QtQuick
import SCMixer.Theme

// Étiquette de section : capitales espacées (+8 %), 11 px, textMuted, suivie d'une phrase d'aide
// facultative en casse normale.
Row {
    id: label
    property string text: ""
    property string help: ""
    spacing: Theme.space2
    Accessible.role: Accessible.Heading
    Accessible.name: help ? text + " · " + help : text

    Text {
        anchors.baseline: helpText.baseline
        text: label.text
        color: Theme.textMuted
        font.pixelSize: Theme.fontCaption
        font.weight: Font.Medium
        font.capitalization: Font.AllUppercase
        font.letterSpacing: Theme.fontCaption * Theme.sectionTracking
    }
    Text {
        id: helpText
        visible: label.help !== ""
        text: label.help
        color: Theme.textMuted
        font.pixelSize: Theme.fontSmall
    }
}
