import QtQuick
import "Contract.js" as Contract
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Theme
import SCMixer.Style as Styled

// Mini-chaîne libellée (audit V-02) : un segment par étage publié (GET …/processing-graph), initiale de
// l'étage, vert = actif, contour ambre = modèle non confirmé, neutre = inactif. Libellé complet en
// infobulle ; un clic ouvre l'étage.
RowLayout {
    id: card
    property var resource: null
    property var settings: null
    readonly property var stages: resource?.graph || []
    // Initiales des étages (identifiants de l'API) ; à défaut, deux lettres du libellé.
    readonly property var initials: ({input: "E", smoothing: "L", inputCompressor: "C", eq: "Ég", hp: "PH", lp: "PB",
        pitch: "T", bandCompressor: "MB", mix: "M", infraHpf: "PHi", sideHpf: "PHl", clipper: "Éc", compressor: "C", limiter: "Lim"})
    signal picked(string stage)
    visible: stages.length > 0
    spacing: 3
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
    Repeater {
        model: card.stages
        delegate: AbstractButton {
            id: segment
            required property var modelData
            objectName: "strip-stage-" + modelData.stage
            Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.minimumWidth: 0
            Layout.preferredHeight: caption.implicitHeight + Theme.space1
            readonly property bool mismatch: !!modelData.requestedModel && modelData.inserted !== false && modelData.loadedModel !== modelData.requestedModel
            Accessible.name: modelData.label + " · " + (mismatch ? qsTr("Modèle non confirmé") : Contract.activationLabel(modelData.enabled, modelData.inserted))
            hoverEnabled: true
            Styled.ToolTip.visible: hovered || visualFocus
            Styled.ToolTip.text: Accessible.name
            background: Rectangle {
                color: segment.modelData.enabled && !segment.mismatch ? Theme.okFaint : segment.hovered ? Theme.bgHover : Theme.bgSubtle
                radius: Theme.radiusTag
                border.width: segment.visualFocus ? Theme.focusRingWidth : segment.mismatch ? 1 : 0
                border.color: segment.visualFocus ? Theme.focusRing : Theme.warn
            }
            contentItem: Text {
                id: caption
                text: card.initials[segment.modelData.stage] || segment.modelData.label.slice(0, 2)
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
                color: segment.mismatch ? Theme.warn : segment.modelData.enabled ? Theme.ok : Theme.textMuted
                font.family: Theme.fontMono
                font.pixelSize: Theme.fontMonoTiny
            }
            onClicked: card.picked(modelData.stage)
        }
    }
}
