import SCMixer.Actions
import QtQuick
import QtQuick.Layouts
import "../controls"
import "../controls/EngineStatus.js" as EngineStatus
import SCMixer.Theme

Rectangle {
    id: bar
    property var recordingResource: null
    property var commands: null
    property var store: null
    property bool connected: false
    property string baseUrl: ""
    property var notifications: null
    property string workspaceError: ""

    readonly property var engine: store ? store.engine : ({})
    readonly property string status: engine.status || ""
    readonly property bool canStart: status === "stopped" || status === "failed"
    readonly property bool running: status === "running"
    readonly property string recordingState: store?.recording?.state || "stopped"

    function lifecycle(action) {
        commands[action](bar, (ok, message) => { if (!ok) notifications?.reportError(message) });
    }
    Connections {
        target: bar.commands
        function onPanicFailed(message) { bar.notifications?.reportError(message) }
    }
    Connections {
        target: bar.recordingResource
        ignoreUnknownSignals: true
        function onStopFailed(message) { bar.notifications?.reportError(message) }
    }

    onWorkspaceErrorChanged: if (workspaceError) notifications?.reportError(workspaceError)

    signal inspectInsert(string sourceId, string instanceId)
    readonly property bool compact: width < Theme.graphCompactWidth || width < 720 && (recordingState === "recording" || recordingState === "paused")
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
                text: bar.width < Theme.graphCompactWidth
                      ? (bar.connected ? qsTr("Moteur %1").arg(EngineStatus.label(bar.status)) : qsTr("API hors ligne"))
                      : !bar.connected
                      ? qsTr("Qt : interface prête  |  Node/API : indisponible (%1)  |  SuperCollider : état inconnu").arg(bar.baseUrl)
                      : qsTr("Qt : interface prête  |  Node/API : connecté  |  SuperCollider : %1").arg(EngineStatus.label(bar.status))
                        + (bar.engine.scsynthPid ? qsTr(" (scsynth PID %1)").arg(bar.engine.scsynthPid) : "")
            }
            ActionButton { objectName: "bar-start"; label: qsTr("Démarrer"); enabled: bar.connected && bar.canStart; onClicked: bar.lifecycle("start") }
            ActionButton { objectName: "bar-stop"; label: qsTr("Arrêter"); enabled: bar.connected && (bar.running || bar.status === "waitingTimox"); onClicked: bar.lifecycle("stop") }
            ActionButton { objectName: "bar-restart"; label: qsTr("Redémarrer"); enabled: bar.connected && bar.running; onClicked: bar.lifecycle("restart") }

        }
        RowLayout {
            spacing: Theme.engineBarGap
            RecordStatus {
                recording: bar.store?.recording || ({})
                connected: bar.connected
                buttonName: "bar-recording-stop"
            }
            ActionButton {
                objectName: "bar-panic"
                label: bar.engine.panic ? qsTr("Rétablir le son") : qsTr("Panic")
                enabled: bar.connected && bar.running
                onClicked: GlobalActions.panic()
            }
        }

        ConfirmButton {
            objectName: "bar-reset-all"
            text: qsTr("Tout réinitialiser")
            confirmText: qsTr("Confirmer : tous les traitements et volumes")
            enabled: bar.connected && bar.running
            onConfirmed: bar.lifecycle("resetProcessing")
        }
    }
}
