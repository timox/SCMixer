import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Theme
import SCMixer.Style as Styled

Rectangle {
    id: card
    property var resource: null
    property var settings: null
    readonly property var stages: resource?.graph || []
    signal picked(string stage)
    visible: stages.length > 0
    implicitHeight: 40
    color: Theme.surfaceBase
    radius: Theme.radiusSm
    Timer {
        id: refresh
        interval: 150
        onTriggered: card.resource?.refresh?.()
    }
    onResourceChanged: refresh.restart()
    onSettingsChanged: refresh.restart()
    Connections {
        target: card.resource?.connected !== undefined ? card.resource : null
        ignoreUnknownSignals: true
        function onConnectedChanged() { refresh.restart() }
    }
    RowLayout {
        id: badges
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 5 }
        spacing: 3
        Repeater {
            model: card.stages
            delegate: AbstractButton {
                required property var modelData
                objectName: "strip-stage-" + modelData.stage
                Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.preferredHeight: 14
                readonly property bool mismatch: !!modelData.requestedModel && modelData.inserted !== false && modelData.loadedModel !== modelData.requestedModel
                Accessible.name: modelData.label + " · " + (mismatch ? qsTr("Modèle non confirmé") : modelData.enabled ? qsTr("Actif") : qsTr("Inactif"))
                hoverEnabled: true
                Styled.ToolTip.visible: hovered || visualFocus
                Styled.ToolTip.text: Accessible.name
                background: Rectangle {
                    color: parent.mismatch ? Theme.stateWarn : parent.modelData.enabled ? Theme.stateOk : "transparent"
                    radius: Theme.radiusXs
                    border.color: parent.visualFocus ? Theme.focusRing : parent.modelData.enabled ? color : Theme.textSecondary
                }
                onClicked: card.picked(modelData.stage)
            }
        }
    }
    Text { anchors.left: badges.left; anchors.bottom: parent.bottom; text: card.stages[0]?.label || ""; color: Theme.textSecondary; font.pixelSize: Theme.fontCaption }
    Text { anchors.right: badges.right; anchors.bottom: parent.bottom; text: card.stages[card.stages.length-1]?.label || ""; color: Theme.textSecondary; font.pixelSize: Theme.fontCaption }
}
