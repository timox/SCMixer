import SCMixer.Actions
import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../controls"
import SCMixer.Theme

Rectangle {
    id: bar
    required property var resource
    property var store: null
    property bool connected: false
    readonly property string errorText: resource?.error || ""

    readonly property var recording: resource?.state || ({})
    readonly property var engine: store && store.engine ? store.engine : ({})
    readonly property string recState: recording.state || "stopped"
    readonly property string engineStatus: engine.status || "stopped"
    readonly property bool engineRunning: engineStatus === "running"
    readonly property var stateLabels: ({ stopped: "arrêté", recording: "enregistrement", paused: "en pause" })
    readonly property var reasonLabels: ({ sizeLimit: "taille limite atteinte", engineStopped: "moteur arrêté" })
    readonly property string timoxInfo: !connected ? "TimoxVasio · API indisponible"
        : engineStatus === "waitingTimox" ? "TimoxVasio · activation des entrées en attente" + (engine.scsynthPid ? " · PID " + engine.scsynthPid : "")
        : engineStatus === "running" ? "TimoxVasio · entrées actives" + (engine.scsynthPid ? " · PID " + engine.scsynthPid : "")
        : engineStatus === "failed" ? "TimoxVasio · " + (engine.error || "moteur en échec")
        : engineStatus === "stopped" ? "TimoxVasio · moteur arrêté"
        : "TimoxVasio · préparation du moteur"
    readonly property color timoxInfoColor: !connected || engineStatus === "failed" ? Theme.mute
        : engineStatus === "waitingTimox" ? Theme.warn
        : engineStatus === "running" ? Theme.ok : Theme.textSecondary

    function statusText() {
        var parts = ["Enregistrement Master : " + (stateLabels[recState] || recState)];
        if (recording.file) {
            parts.push(status.duration(recording.recordedSeconds));
            parts.push((recording.bytes / 1000000).toFixed(1) + " Mo");
            parts.push(String(recording.file).split(/[\\/]/).pop());
        }
        if (recording.stopReason === "error")
            parts.push("erreur : " + (recording.error || ""));
        else if (recording.stopReason && reasonLabels[recording.stopReason])
            parts.push(reasonLabels[recording.stopReason]);
        return parts.join(" — ");
    }

    implicitWidth: 300
    implicitHeight: column.implicitHeight + 12
    color: recState === "recording" ? Theme.dangerBg : (recState === "paused" ? Theme.cautionBg : Theme.bgSurface)

    Column {
        id: column
        x: 6
        y: 6
        width: Math.max(0, bar.width - 12)
        spacing: 6

        Flow {
            width: parent.width
            spacing: 6
            RecordStatus {
                id: status
                recording: bar.recording
                connected: bar.connected
                buttonName: "rec-stop"
            }
            ActionButton {
                objectName: "rec-pause"
                label: "Pause"
                visible: bar.recState === "recording"
                enabled: bar.connected && visible
                onClicked: GlobalActions.pauseRecording()
            }
            ActionButton {
                objectName: "rec-resume"
                label: "Reprendre"
                visible: bar.recState === "paused"
                enabled: bar.connected && visible
                onClicked: bar.resource.resume()
            }
            Styled.ComboBox {
                id: format
                objectName: "rec-format"
                width: Math.min(160, parent.width)
                visible: bar.recState === "stopped"
                enabled: visible
                Accessible.name: "Format WAV"
                textRole: "text"
                valueRole: "value"
                model: [
                    { text: "16 bits", value: "int16" },
                    { text: "24 bits", value: "int24" },
                    { text: "32 bits flottants", value: "float" }
                ]
                currentIndex: 1
            }
            ActionButton {
                objectName: "rec-start"
                label: "Enregistrer"
                visible: bar.recState === "stopped"
                enabled: bar.connected && bar.engineRunning && visible
                onClicked: bar.resource.start(format.currentValue)
            }
        }
        Text {
            objectName: "rec-status"
            width: parent.width
            wrapMode: Text.Wrap
            color: Theme.textPrimary
            font.pixelSize: Theme.fontNormal
            text: bar.statusText()
        }
        Text {
            objectName: "rec-error"
            width: parent.width
            wrapMode: Text.Wrap
            visible: bar.errorText !== ""
            text: bar.errorText
            color: Theme.mute
            font.pixelSize: Theme.fontSmall
        }
        Text {
            objectName: "timox-info"
            width: parent.width
            wrapMode: Text.Wrap
            text: bar.timoxInfo
            color: bar.timoxInfoColor
            font.pixelSize: Theme.fontSmall
        }
    }
}
