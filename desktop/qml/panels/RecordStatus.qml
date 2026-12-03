import QtQuick
import QtQuick.Layouts
import SCMixer.Actions
import SCMixer.Theme
import "../controls"

RowLayout {
    id: status
    required property var recording
    required property bool connected
    required property string buttonName
    signal stopping()
    visible: recording.state === "recording" || recording.state === "paused"

    function duration(seconds) {
        const total = Math.floor(seconds || 0)
        return Math.floor(total / 3600) + ":" + String(Math.floor(total / 60) % 60).padStart(2, "0")
            + ":" + String(total % 60).padStart(2, "0")
    }
    Text {
        color: status.recording.state === "paused" ? Theme.stateWarn : Theme.textPrimary
        font.pixelSize: Theme.fontSmall
        text: (status.recording.state === "paused" ? qsTr("Pause") : "REC") + " · "
            + status.duration(status.recording.recordedSeconds)
            + (status.recording.sampleFormat ? " · " + ({int16:"16 bits", int24:"24 bits", float:"32 bits flottants"}[status.recording.sampleFormat] || status.recording.sampleFormat) : "")
    }
    ActionButton {
        objectName: status.buttonName
        label: qsTr("Arrêter")
        Accessible.name: qsTr("Arrêter l’enregistrement Master")
        enabled: status.connected && status.visible
        onClicked: { status.stopping(); GlobalActions.stopRecording() }
    }
}
