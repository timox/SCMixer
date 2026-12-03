import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../controls"
import SCMixer.Theme

// Enregistrement WAV de la sortie Master (POST /api/recording/start|pause|resume|stop). L'état, la durée,
// la taille et le fichier sont ceux publiés par l'API (GET /api/recording, événement recordingChanged) ;
// seules leurs mises en forme (h:mm:ss, Mo, nom du fichier) sont faites ici.
Rectangle {
    id: bar
    property var client: null
    property var store: null
    property bool connected: false
    property string errorText: ""

    readonly property var recording: store && store.recording ? store.recording : ({})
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
        : engineStatus === "running" ? Theme.ok : Theme.dim

    function command(action, body) {
        errorText = "";
        client.post("/api/recording/" + action, body);
    }
    function duration(seconds) {
        var s = Math.floor(seconds || 0);
        var m = Math.floor(s / 60) % 60;
        var h = Math.floor(s / 3600);
        return h + ":" + (m < 10 ? "0" : "") + m + ":" + (s % 60 < 10 ? "0" : "") + (s % 60);
    }
    function statusText() {
        var parts = ["Enregistrement Master : " + (stateLabels[recState] || recState)];
        if (recording.file) {
            parts.push(duration(recording.recordedSeconds));
            parts.push((recording.bytes / 1000000).toFixed(1) + " Mo");
            parts.push(String(recording.file).split(/[\\/]/).pop());
        }
        if (recording.stopReason === "error")
            parts.push("erreur : " + (recording.error || ""));
        else if (recording.stopReason && reasonLabels[recording.stopReason])
            parts.push(reasonLabels[recording.stopReason]);
        return parts.join(" — ");
    }

    Connections {
        target: bar.client
        ignoreUnknownSignals: true
        function onRequestFailed(method, path, code, message) {
            if (path.indexOf("/api/recording") === 0)
                bar.errorText = message;
        }
    }

    implicitWidth: 300
    implicitHeight: column.implicitHeight + 12
    color: recState === "recording" ? Theme.dangerBg : (recState === "paused" ? Theme.cautionBg : Theme.panel)

    Column {
        id: column
        x: 6
        y: 6
        width: Math.max(0, bar.width - 12)
        spacing: 6

        Flow {
            width: parent.width
            spacing: 6
            ActionButton {
                objectName: "rec-stop"
                label: "Arrêter l’enregistrement"
                visible: bar.recState !== "stopped"
                enabled: bar.connected && visible
                onClicked: bar.command("stop")
            }
            ActionButton {
                objectName: "rec-pause"
                label: "Pause"
                visible: bar.recState === "recording"
                enabled: bar.connected && visible
                onClicked: bar.command("pause")
            }
            ActionButton {
                objectName: "rec-resume"
                label: "Reprendre"
                visible: bar.recState === "paused"
                enabled: bar.connected && visible
                onClicked: bar.command("resume")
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
                onClicked: bar.command("start", { sampleFormat: format.currentValue })
            }
        }
        Text {
            objectName: "rec-status"
            width: parent.width
            wrapMode: Text.Wrap
            color: Theme.text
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
