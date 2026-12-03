import SCMixer.Actions
import QtQuick
import QtQuick.Layouts
import "../controls"
import SCMixer.Theme

// Barre permanente en haut de la fenêtre : connexion à l'API, état du moteur (sclang + scsynth) et ses
// commandes (POST /api/engine/start|stop|restart), remise à zéro de tous les traitements
// (POST /api/processing/reset, à confirmer : volumes compris). L'état affiché est celui publié par l'API.
Rectangle {
    id: bar
    property var recordingResource: null
    property var client: null
    property var store: null
    property bool connected: false
    property string baseUrl: ""
    property string errorText: ""
    property string workspaceError: ""

    readonly property var engine: store ? store.engine : ({})
    readonly property string status: engine.status || ""
    readonly property bool canStart: status === "stopped" || status === "failed"
    readonly property bool running: status === "running"
    readonly property string recordingState: store?.recording?.state || "stopped"
    readonly property var statusLabels: ({ stopped: "arrêté", starting: "démarrage", waitingTimox: "attente TimoxVasio", restoring: "restauration", running: "en marche",
                                           stopping: "arrêt en cours", failed: "en échec" })

    function lifecycle(action) { errorText = ""; client.post("/api/engine/" + action); }

    Connections {
        target: bar.client
        ignoreUnknownSignals: true
        function onRequestFailed(method, path, code, message) {
            if (path.indexOf("/api/engine/") === 0 || path.indexOf("/api/processing/") === 0)
                bar.errorText = message;
        }
    }

    Connections {
        target: bar.recordingResource
        ignoreUnknownSignals: true
        function onStopFailed(message) { bar.errorText = message }
    }

    signal inspectInsert(string sourceId, string instanceId)
    readonly property bool compact: width < 720 && (recordingState === "recording" || recordingState === "paused")
    implicitHeight: (compact ? 98 : 36) + (alerts.visible ? alerts.implicitHeight + 4 : 0)
    InsertFailureBanner {
        id: alerts
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 3
        failures: bar.store?.insertFailures || []
        onInspect: (sourceId, instanceId) => bar.inspectInsert(sourceId, instanceId)
    }
    color: !connected || status === "failed" ? Theme.dangerBg : (running ? Theme.bg : (status === "waitingTimox" ? Theme.cautionBg : Theme.panel))

    GridLayout {
        columns: bar.compact ? 1 : 3
        rowSpacing: 0
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: bar.compact ? 98 : 36
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        columnSpacing: Theme.engineBarGap

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.engineBarGap

            Text {
                objectName: "engine-status"
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                elide: Text.ElideRight
                color: Theme.text
                font.pixelSize: Theme.fontNormal
                text: !bar.connected
                      ? "Qt : interface prête  |  Node/API : indisponible (" + bar.baseUrl + ")  |  SuperCollider : état inconnu"
                      : "Qt : interface prête  |  Node/API : connecté  |  SuperCollider : "
                        + (bar.statusLabels[bar.status] || "état inconnu")
                        + (bar.engine.scsynthPid ? " (scsynth PID " + bar.engine.scsynthPid + ")" : "")
            }
            ActionButton { objectName: "bar-start"; label: "Démarrer"; enabled: bar.connected && bar.canStart; onClicked: bar.lifecycle("start") }
            ActionButton { objectName: "bar-stop"; label: "Arrêter"; enabled: bar.connected && (bar.running || bar.status === "waitingTimox"); onClicked: bar.lifecycle("stop") }
            ActionButton { objectName: "bar-restart"; label: "Redémarrer"; enabled: bar.connected && bar.running; onClicked: bar.lifecycle("restart") }
            Text {
                visible: text.length > 0
                Layout.maximumWidth: Math.max(100, bar.width / 5)
                elide: Text.ElideRight
                text: bar.errorText || bar.workspaceError || (bar.status === "failed" ? bar.engine.error || "" : "")
                color: Theme.mute
                font.pixelSize: Theme.fontSmall
            }
        }
        RowLayout {
            spacing: Theme.engineBarGap
            RecordStatus {
                recording: bar.store?.recording || ({})
                connected: bar.connected
                buttonName: "bar-recording-stop"
                onStopping: bar.errorText = ""
            }
            ActionButton {
                objectName: "bar-panic"
                label: bar.engine.panic ? "Rétablir le son" : "Panic"
                enabled: bar.connected && bar.running
                onClicked: {
                    bar.errorText = ""
                    GlobalActions.panic()
                }
            }
        }

        ConfirmButton {
            objectName: "bar-reset-all"
            text: "Tout réinitialiser"
            confirmText: "Confirmer : tous les traitements et volumes"
            enabled: bar.connected && bar.running
            onConfirmed: { bar.errorText = ""; bar.client.post("/api/processing/reset"); }
        }
    }
}
