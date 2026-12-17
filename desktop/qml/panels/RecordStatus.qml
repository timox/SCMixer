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
    property bool detailed: false
    property string stopLabel: detailed ? qsTr("Arrêter la prise") : qsTr("Arrêter")
    readonly property string formatLabel: ({int16:"16 bits", int24:"24 bits", float:"32 bits flottants"}[recording.sampleFormat] || recording.sampleFormat || "")
    signal stopping()
    visible: recording.state === "recording" || recording.state === "paused"

    function duration(seconds) {
        const total = Math.floor(seconds || 0)
        return Math.floor(total / 3600) + ":" + String(Math.floor(total / 60) % 60).padStart(2, "0")
            + ":" + String(total % 60).padStart(2, "0")
    }
    Rectangle {
        width: 8; height: 8; radius: width/2
        color: status.recording.state === "paused" ? Theme.warn : Theme.recActive
    }
    Text {
        color: status.recording.state === "paused" ? Theme.warn : Theme.stateDangerText
        font.pixelSize: Theme.fontSmall; font.weight: Font.DemiBold
        text: status.recording.state === "paused" ? qsTr("Pause") : status.detailed ? qsTr("En cours") : "REC"
    }
    Text {
        visible: !status.detailed
        font.family: Theme.fontMono
        color: status.recording.state === "paused" ? Theme.warn : Theme.textPrimary
        font.pixelSize: Theme.fontMonoNormal
        text: status.duration(status.recording.recordedSeconds)
            + (status.formatLabel ? " · " + status.formatLabel : "")
    }
    ActionButton {
        objectName: status.buttonName
        label: status.stopLabel
        Layout.preferredHeight: status.detailed ? 32 : implicitHeight
        // Largeur naturelle, mais le bouton peut se réduire plutôt que déborder de la carte Prise.
        Layout.fillWidth: status.detailed
        Layout.maximumWidth: implicitWidth
        contentItem: Text {
            text: parent.text
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
            color: status.detailed ? Theme.onAccent : Theme.textPrimary
            font.pixelSize: status.detailed ? Theme.fontNormal : Theme.fontSmall
            font.weight: status.detailed ? Font.DemiBold : Font.Normal
        }
        background: Rectangle {
            radius: Theme.radiusControl
            color: status.detailed ? Theme.mute : parent.down ? Theme.bgRaised : "transparent"
            border.color: parent.visualFocus || parent.hovered ? Theme.focusRing : Theme.controlBorder
        }
        Accessible.name: qsTr("Arrêter l’enregistrement Master")
        enabled: status.connected && status.visible
        onClicked: { status.stopping(); GlobalActions.stopRecording() }
    }
}
