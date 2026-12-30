import SCMixer.Actions
import QtQuick
import SCMixer.Style as Styled
import QtQuick.Layouts
import "../controls"
import SCMixer.Theme

// Barre d'outils unique (lot 4) : marque, navigation fournie par la fenêtre, action principale de
// l'écran, prise en cours, PANIC, Réinitialiser le mixage, réglages. L'état du moteur est dans la barre d'état.
Rectangle {
    id: bar
    property var recordingResource: null
    property var commands: null
    property var store: null
    property bool connected: false
    property bool reusedService: false
    signal serviceKept()
    property var notifications: null
    property string workspaceError: ""
    property string primaryText: ""
    property bool primaryEnabled: false
    property var settingsMenu: null
    default property alias navigation: navigationRow.data

    readonly property var engine: store ? store.engine : ({})
    readonly property string status: engine.status || ""
    readonly property bool canStart: status === "stopped" || status === "failed"
    readonly property bool running: status === "running"

    signal primaryTriggered()
    signal inspectInsert(string sourceId, string instanceId)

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

    implicitHeight: toolbar.height + (alerts.visible ? alerts.implicitHeight + Theme.space1 : 0)
                    + (recovery.visible ? recovery.implicitHeight + Theme.space2 : 0)
    RowLayout {
        id: recovery
        objectName: "recovered-engine"
        visible: bar.reusedService && bar.connected && (bar.running || bar.status === "waitingTimox")
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: Theme.space3
        y: toolbar.height + Theme.space1
        Text {
            Layout.fillWidth: true
            color: Theme.textPrimary
            font.pixelSize: Theme.fontNormal
            wrapMode: Text.Wrap
            text: qsTr("Moteur déjà lancé. Fermer cette fenêtre le laisse actif. L’arrêt coupe le son et libère les ports ASIO.")
        }
        ActionButton {
            objectName: "keep-engine"
            label: qsTr("Garder actif")
            onClicked: bar.serviceKept()
        }
        ConfirmButton {
            objectName: "stop-recovered"
            property bool pending: false
            enabled: !!bar.commands && !pending
            text: qsTr("Arrêter le moteur")
            confirmText: qsTr("Couper le son ?")
            onConfirmed: {
                pending = true
                bar.commands.stop(bar, (ok, message) => {
                    pending = false
                    if (ok) bar.serviceKept()
                    else bar.notifications?.reportError(message)
                })
            }
        }
    }
    color: Theme.bgPanel
    Rectangle { y: toolbar.height - 1; width: parent.width; height: 1; color: Theme.borderHairline }
    InsertFailureBanner {
        id: alerts
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 3
        failures: bar.store?.insertFailures || []
        onInspect: (sourceId, instanceId) => bar.inspectInsert(sourceId, instanceId)
    }

    GridLayout {
        id: toolbar
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: Theme.space3
        anchors.rightMargin: Theme.space3
        readonly property bool narrow: width < 560
        columns: width < actions.implicitWidth + 440 ? 1 : 2
        columnSpacing: Theme.space2
        rowSpacing: Theme.space2
        height: Math.max(Theme.toolbarHeight, implicitHeight + Theme.space2)

        RowLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            clip: true
            spacing: Theme.space2
            Rectangle {
                visible: !toolbar.narrow
                implicitWidth: 22; implicitHeight: 22
                radius: Theme.radiusSmall
                color: Theme.accentFaint
                border.color: Theme.accentRing
                Text { anchors.centerIn: parent; text: "SC"; color: Theme.accent; font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoSmall }
            }
            Text {
                visible: !toolbar.narrow
                Layout.rightMargin: Theme.space2
                text: qsTr("SCMixer"); color: Theme.textStrong
                font.weight: Font.DemiBold; font.family: Theme.fontSans; font.pixelSize: Theme.fontTitle
            }
            RowLayout {
                id: navigationRow
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: Theme.space2
            }
        }
        GridLayout {
            id: actions
            columns: toolbar.narrow ? 2 : 5
            columnSpacing: Theme.space2
            rowSpacing: Theme.space1
            Layout.alignment: Qt.AlignRight
            ActionButton {
                objectName: "bar-primary-action"
                visible: !!bar.primaryText
                variant: "primary"
                size: "standard"
                text: "+ " + bar.primaryText
                Accessible.name: bar.primaryText
                enabled: bar.primaryEnabled
                onClicked: bar.primaryTriggered()
            }
            RecordStatus {
                detailed: toolbar.narrow
                stopLabel: qsTr("Arrêter")
                recording: bar.store?.recording || ({})
                connected: bar.connected
                buttonName: "bar-recording-stop"
            }
            ActionButton {
                objectName: "bar-panic"
                label: bar.engine.panic ? qsTr("Rétablir le son") : qsTr("PANIC")
                implicitHeight: Theme.controlHeight; implicitWidth: Math.max(70, implicitContentWidth + 16)
                contentItem: Text { text: parent.text; color: Theme.stateDangerText; font.pixelSize: Theme.fontSmall; font.weight: Font.DemiBold; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                background: Rectangle { radius: Theme.radiusControl; color: Theme.muteFaint; border.width: 2; border.color: parent.visualFocus ? Theme.focusRing : Theme.mute }
                Styled.ToolTip.visible: hovered || visualFocus
                Styled.ToolTip.text: qsTr("Panic · Ctrl+Échap")
                enabled: bar.connected && bar.running
                onClicked: GlobalActions.panic()
            }
            ConfirmButton {
                objectName: "bar-reset-all"
                implicitHeight: Theme.controlHeight
                text: qsTr("Réinitialiser le mixage")
                confirmText: toolbar.narrow ? qsTr("Tout réinitialiser ?") : qsTr("Confirmer : tous les traitements et volumes")
                enabled: bar.connected && bar.running
                onConfirmed: bar.lifecycle("resetProcessing")
            }
            ActionButton {
                id: settingsButton
                objectName: "bar-settings"
                visible: !!bar.settingsMenu
                size: "standard"
                implicitWidth: Theme.controlHeight
                text: "⚙"
                Accessible.name: qsTr("Réglages de l’affichage")
                Styled.ToolTip.visible: hovered || visualFocus
                Styled.ToolTip.text: Accessible.name
                onClicked: bar.settingsMenu.popup(settingsButton, 0, settingsButton.height)
            }
        }
    }
}
