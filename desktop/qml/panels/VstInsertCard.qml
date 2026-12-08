import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Theme
import "../controls"

Pane {
    id: card

    required property var instance
    required property int position
    required property bool connected
    required property bool pending
    required property bool controlsOpen
    signal showControls()
    signal eject()
    signal remove()
    signal replace()
    property bool canReplace: false
    readonly property string instanceId: instance.instanceId
    readonly property var stateTable: ({
        opening: {label: qsTr("Ouverture…"), color: Theme.stateWarn, eject: true},
        active: {label: qsTr("Actif"), color: Theme.stateOk, eject: true},
        unresponsive: {label: qsTr("Chaîne sans réponse"), color: Theme.stateWarn, eject: true},
        failed: {label: qsTr("En panne"), color: Theme.stateDanger, fault: true, direct: true, eject: true},
        missing: {label: qsTr("Introuvable"), color: Theme.stateDanger, fault: true, direct: true},
        ejected: {label: qsTr("Éjecté"), color: Theme.textSecondary, direct: true}
    })
    readonly property var statusInfo: stateTable[instance.status] || {label: instance.status || qsTr("Inconnu"), color: Theme.textSecondary}
    readonly property bool fault: statusInfo.fault === true
    padding: Theme.graphSectionGap
    background: Rectangle {
        color: card.fault ? Theme.dangerBg : Theme.surfaceRaised
        radius: Theme.radiusXl
        border.color: card.fault ? Theme.stateDanger : Theme.controlBorder
    }

    contentItem: ColumnLayout {
        spacing: Theme.graphControlGap
        RowLayout {
            Layout.fillWidth: true
            GraphBadge { kind: "vst" }
            Label {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: card.position + ". " + (card.instance.name || card.instanceId)
                color: Theme.textPrimary
                font.weight: Font.DemiBold
                font.pixelSize: Theme.fontNormal
                wrapMode: Text.Wrap
                textFormat: Text.PlainText
            }
            Rectangle {
                implicitWidth: Theme.graphPinSize
                implicitHeight: implicitWidth
                radius: width / 2
                color: card.statusInfo.color
            }
            Label {
                objectName: "vst-status-" + card.instanceId
                text: card.statusInfo.label
                textFormat: Text.PlainText
                color: card.fault ? Theme.stateDangerText : Theme.textPrimary
                font.pixelSize: Theme.fontSmall
                wrapMode: Text.Wrap
                Layout.maximumWidth: Math.max(Theme.cellWidthDense, card.availableWidth / 3)
            }
        }
        Label {
            text: qsTr("instance %1").arg(card.instanceId.slice(0, 8))
            color: Theme.textSecondary
            font.family: Theme.fontMono
            font.pixelSize: Theme.fontCaption
        }
        Label {
            Layout.fillWidth: true
            color: card.fault ? Theme.stateDangerText : Theme.textSecondary
            font.pixelSize: Theme.fontSmall
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            text: [card.instance.reason, card.statusInfo.direct
                ? (card.instance.directConfirmed === true ? qsTr("Chemin direct confirmé") : qsTr("Chemin direct à confirmer")) : ""]
                .filter(Boolean).join(" · ")
            visible: !!text
        }
        Flow {
            Layout.fillWidth: true
            Layout.preferredHeight: childrenRect.height
            spacing: Theme.graphControlGap
            ActionButton {
                objectName: "vst-controls-" + card.instanceId
                visible: card.instance.status === "active"
                enabled: card.connected
                label: qsTr("Paramètres")
                checked: card.controlsOpen
                onClicked: card.showControls()
            }
            ActionButton {
                objectName: "vst-eject-" + card.instanceId
                label: qsTr("Éjecter")
                enabled: card.connected && !card.pending && card.instance.generation !== null && card.statusInfo.eject === true
                onClicked: card.eject()
            }
            ConfirmButton {
                objectName: "vst-replace-" + card.instanceId
                visible: card.instance.status === "missing"
                text: qsTr("Remplacer par la sélection…")
                confirmText: qsTr("Confirmer le remplacement")
                enabled: card.canReplace && card.connected && !card.pending
                onConfirmed: card.replace()
            }
            ConfirmButton {
                objectName: "vst-remove-" + card.instanceId
                text: qsTr("Retirer…")
                confirmText: qsTr("Confirmer le retrait")
                enabled: card.connected && !card.pending
                onConfirmed: card.remove()
            }
        }
    }
}
