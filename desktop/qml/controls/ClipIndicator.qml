import QtQuick
import SCMixer.Theme

Text {
    id: lamp
    required property var store
    required property string output
    readonly property bool lit: hold.running
    objectName: "clip-indicator-" + output
    text: lit ? qsTr("● CLIP") : qsTr("○ Clip")
    color: lit ? Theme.warn : Theme.textSecondary
    font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoSmall
    Accessible.role: Accessible.StaticText
    Accessible.name: lit ? qsTr("Écrêtage détecté sur %1").arg(output) : qsTr("Aucun écrêtage récent sur %1").arg(output)
    onOutputChanged: hold.stop()
    Timer { id: hold; interval: 500 }
    Connections {
        target: lamp.store
        function onOutputClipped(output) {
            if (output === lamp.output)
                hold.restart()
        }
    }
}
