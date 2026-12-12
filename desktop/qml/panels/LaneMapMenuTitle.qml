import QtQuick
import SCMixer.Theme

// Titre de section d'un menu de la carte (petites capitales grises).
Item {
    property alias text: label.text
    implicitWidth: label.implicitWidth + 2 * Theme.space3
    implicitHeight: label.implicitHeight + Theme.space2
    height: visible ? implicitHeight : 0
    Text {
        id: label
        x: Theme.space3
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.space1 / 2
        color: Theme.textMuted
        font.pixelSize: Theme.fontMonoTiny
        font.capitalization: Font.AllUppercase
    }
}
