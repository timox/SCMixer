import SCMixer.Actions
import QtQuick
import SCMixer.Style as Styled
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
    property string contextLabel: ""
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
    color: !connected || status === "failed" ? Theme.dangerBg : (running ? Theme.bgPanel : (status === "waitingTimox" ? Theme.cautionBg : Theme.bgSurface))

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

            Text { text: qsTr("SCMixer"); color: Theme.textStrong; font.weight: Font.DemiBold; font.family: Theme.fontSans }
            Text {
                visible: !!bar.contextLabel && !bar.compact
                Layout.maximumWidth: bar.width/4
                elide: Text.ElideRight
                text: bar.contextLabel; color: Theme.textPrimary; font.pixelSize: Theme.fontNormal
            }
            RowLayout {
                id: chips
                objectName: "engine-status"
                Layout.fillWidth: true; Layout.minimumWidth: 0
                clip: true; spacing: 4
                readonly property string text: qsTr("Qt : interface prête · API : %1 · SuperCollider : %2")
                    .arg(bar.connected ? qsTr("connectée") : qsTr("hors ligne"))
                    .arg(EngineStatus.label(bar.status))
                readonly property real sampleRate: bar.store?.runtime?.sampleRateActual || bar.engine.audioClock?.sampleRate || 0
                Repeater {
                    model: [
                        {label:"Qt", color:Theme.ok},
                        {label:"API", color:bar.connected ? Theme.ok : Theme.mute},
                        {label:"scsynth" + (chips.sampleRate > 0 ? " · " + (chips.sampleRate/1000).toLocaleString(Qt.locale(),"g",3) + " kHz" : ""),
                         color:bar.running ? Theme.ok : bar.status === "failed" ? Theme.mute : Theme.warn}]
                    delegate: Rectangle {
                        required property var modelData
                        implicitHeight: 24; implicitWidth: chipText.implicitWidth + 26
                        color: Theme.bgSurface; radius: height/2
                        Rectangle { x: 7; anchors.verticalCenter: parent.verticalCenter; width: 8; height: width; radius: width/2; color: modelData.color }
                        Text { id: chipText; x: 19; anchors.verticalCenter: parent.verticalCenter; text: modelData.label; color: Theme.textSecondary; font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoSmall }
                        HoverHandler { id: chipHover }
                        Styled.ToolTip.visible: chipHover.hovered
                        Styled.ToolTip.text: chips.text
                    }
                }
                Item { Layout.fillWidth: true }
            }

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
                label: bar.engine.panic ? qsTr("Rétablir le son") : qsTr("PANIC")
                implicitHeight: 30; implicitWidth: Math.max(70, implicitContentWidth + 16)
                contentItem: Text { text: parent.text; color: Theme.stateDangerText; font.pixelSize: Theme.fontSmall; font.weight: Font.DemiBold; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                background: Rectangle { radius: Theme.radiusControl; color: "transparent"; border.width: 2; border.color: parent.visualFocus ? Theme.focusRing : Theme.mute }
                Styled.ToolTip.visible: hovered || visualFocus
                Styled.ToolTip.text: qsTr("Panic · Ctrl+Échap")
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
