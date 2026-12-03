import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"
import "../controls/Contract.js" as Contract
import SCMixer.Theme

Item {
    id: overview
    required property var resource
    required property var store
    required property bool connected
    signal stageSelected(string scope, string target, string stage)
    readonly property var snapshot: resource?.document?.targets ? resource.document : null

    function scheduleRefresh() {
        if (visible && connected && !debounce.running) debounce.start()
    }
    onVisibleChanged: scheduleRefresh()
    onConnectedChanged: scheduleRefresh()
    Component.onCompleted: scheduleRefresh()
    Timer {
        id: debounce
        interval: 120
        onTriggered: if (overview.visible && overview.connected) overview.resource?.refresh()
    }
    Connections {
        target: overview.store
        function onEngineChanged() { overview.scheduleRefresh() }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 8
        Text {
            Layout.fillWidth: true
            text: qsTr("Vue d’ensemble des traitements")
            color: Theme.text
            font.pixelSize: Theme.fontTitle
            font.bold: true
        }
        Text {
            Layout.fillWidth: true
            visible: !overview.snapshot || overview.snapshot.engineStatus !== "running"
            text: overview.snapshot ? qsTr("Moteur hors service · états enregistrés")
                                     : (overview.resource?.loading ? qsTr("Lecture des états…") : "")
            color: Theme.dim
            font.pixelSize: Theme.fontSmall
        }
        ErrorBanner { id: errorBanner; Layout.fillWidth: true; text: overview.resource?.error || ""; onDismissed: overview.resource.dismissError() }
        ListView {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 8
            model: overview.snapshot ? overview.snapshot.targets : []
            ScrollBar.vertical: Styled.ScrollBar { id: scrollbar; policy: ScrollBar.AsNeeded }
            delegate: Rectangle {
                id: card
                required property var modelData
                width: list.width - scrollbar.implicitWidth
                height: fields.implicitHeight + 16
                radius: Theme.radiusXl
                color: Theme.panel
                border.color: Theme.line

                ColumnLayout {
                    id: fields
                    x: 8
                    y: 8
                    width: card.width - 16
                    spacing: 6
                    Text {
                        Layout.fillWidth: true
                        text: card.modelData.label + " · " + (card.modelData.width === 1
                            ? qsTr("canal %1").arg(card.modelData.firstChannel)
                            : qsTr("%1 %2/%3").arg(card.modelData.scope === "output" ? qsTr("sorties") : qsTr("canaux"))
                                .arg(card.modelData.firstChannel).arg(card.modelData.firstChannel + card.modelData.width - 1))
                        elide: Text.ElideRight
                        color: Theme.text
                        font.pixelSize: Theme.fontTitle
                        font.bold: true
                    }
                    Flow {
                        Layout.fillWidth: true
                        spacing: 6
                        Repeater {
                            model: card.modelData.stages
                            delegate: Button {
                                id: stageButton
                                required property var modelData
                                objectName: "overview-" + card.modelData.id + "-" + modelData.stage
                                readonly property bool stageActive: modelData.enabled
                                text: modelData.label + "\n" + Contract.activationLabel(stageActive)
                                onClicked: overview.stageSelected(card.modelData.scope, card.modelData.id, modelData.stage)
                                contentItem: Text {
                                    text: stageButton.text
                                    color: Theme.text
                                    font.pixelSize: Theme.fontSmall
                                    verticalAlignment: Text.AlignVCenter
                                }
                                background: Rectangle {
                                    radius: Theme.radiusMd
                                    color: stageButton.down ? Theme.line : Theme.panel2
                                    border.color: stageButton.activeFocus || stageButton.hovered ? Theme.accent
                                        : stageButton.stageActive ? Theme.ok : Theme.line
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
