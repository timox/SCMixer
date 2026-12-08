import "../dsp"
import QtQuick
import SCMixer.Style as Styled
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"
import SCMixer.Theme
import "../controls/Contract.js" as Contract

// La carte ouvre l’étage choisi et les réglages de mixage suivent l’état confirmé.
// Chaque contrôle envoie les champs modifiés à l'API ; l'affichage suit l'état confirmé.
Rectangle {
    id: strip
    property var dspLibrary: null
    required property var resource
    property var client: null
    property var parameters: ({})
    property string sourceId: ""
    property string name: ""
    property var inputs: []
    property var warnings: []
    property int channelCount: 0
    property var processing: ({})
    property var meterModel: null
    signal processingRequested(string stage)
    signal editRequested()

    readonly property string mixStage: Contract.mixStage(parameters.source)

    function d(stage, key) { return Contract.field(parameters, "source", stage, key) || ({}); }
    function send(stage, key, v) {
        resource?.setField(stage, key, v);
    }

    objectName: "strip-" + sourceId
    implicitWidth: Theme.sourceStripWidth
    implicitHeight: contentLayout.implicitHeight + 2 * contentLayout.anchors.margins
    color: Theme.bgSurface
    radius: Theme.radiusCard
    border.color: Theme.borderStrong

    ColumnLayout {
        id: contentLayout
        anchors.fill: parent
        anchors.margins: 8
        spacing: Theme.density === "compact" ? 6 : 8

        Text {
            Layout.fillWidth: true
            topPadding: 4
            bottomPadding: 4
            text: strip.name
            color: Theme.textPrimary
            font.pixelSize: Theme.fontTitle
            font.weight: Font.DemiBold
            elide: Text.ElideRight
            AbstractButton {
                anchors.fill: parent; Accessible.name: qsTr("Modifier la source %1").arg(strip.name)
                background: Rectangle { color: "transparent"; border.color: parent.visualFocus ? Theme.focusRing : "transparent" }
                onClicked: strip.editRequested()
            }
        }
        Text {
            Layout.fillWidth: true
            text: (strip.warnings.length ? "● " : "") + strip.sourceId + " · " + Contract.inputSummary(strip.inputs, true)
            elide: Text.ElideRight
            color: strip.warnings.length ? Theme.warn : Theme.textSecondary
            HoverHandler { id: channelHover }
            Styled.ToolTip.visible: channelHover.hovered
            Styled.ToolTip.text: [text, ...strip.warnings.map(w => w.text)].join("\n")
            font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal
        }

        StripChainMap {
            Layout.fillWidth: true
            resource: strip.resource; settings: strip.processing
            onPicked: stage => strip.processingRequested(stage)
        }
        StripLevels {
            dspView: mixSheet
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.minimumHeight: 90; Layout.preferredHeight: 125
            faderName: "fader-volume"
            descriptor: strip.d(strip.mixStage,"volume")
            value: strip.processing[strip.mixStage]
            meterModel: strip.meterModel
            channels: strip.inputs.length ? strip.inputs : [{id:"source"}]
            onMoved: v => strip.send(strip.mixStage,"volume",v)
        }
        Text {
            readonly property var peak: strip.meterModel?.levels.source?.peakDb
            text: qsTr("pic %1").arg(Number.isFinite(peak) && peak >= -60 ? peak.toLocaleString(Qt.locale(),"f",1) : "—")
            color: peak > -1 ? Theme.stateDangerText : Theme.textSecondary
            font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal
        }
        Repeater {
            model: ["balance","cue"]
            delegate: ColumnLayout {
                id: adjustment
                required property string modelData
                readonly property var desc: strip.d(strip.mixStage,modelData)
                readonly property real confirmed: strip.processing[strip.mixStage]?.[modelData] ?? 0
                visible: !!desc.key
                Layout.fillWidth: true; spacing: 0
                Text {
                    text: adjustment.modelData === "balance" ? Theme.formatBalance(adjustment.confirmed) : qsTr("Cue · %1 %").arg(Math.round(adjustment.confirmed*100))
                    color: Theme.textSecondary; font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal
                }
                Slider {
                    id: slider
                    objectName: "strip-" + adjustment.modelData
                    Layout.fillWidth: true; implicitHeight: 18
                    Accessible.name: adjustment.desc.label || adjustment.modelData
                    from: adjustment.desc.min ?? 0; to: adjustment.desc.max ?? 1; stepSize: adjustment.desc.step ?? 0
                    background: Rectangle {
                        x: slider.leftPadding; y: slider.topPadding+(slider.availableHeight-height)/2
                        width: slider.availableWidth; height: 4; radius: Theme.radiusTag; color: Theme.controlBorder
                    }
                    handle: Rectangle {
                        x: slider.leftPadding + slider.visualPosition*(slider.availableWidth-width)
                        y: slider.topPadding+(slider.availableHeight-height)/2
                        width: 3; height: 12; color: slider.visualFocus ? Theme.focusRing : Theme.accent
                    }
                    value: adjustment.confirmed
                    hoverEnabled: true
                    onHoveredChanged: mixSheet.highlightControl(adjustment.modelData,hovered)
                    Rectangle {
                        anchors.fill: parent; color: "transparent"; radius: Theme.radiusSmall
                        border.color: Theme.dspHighlight; visible: mixSheet.highlightedKeys.includes(adjustment.modelData)
                    }
                    onMoved: { strip.send(strip.mixStage, adjustment.modelData, value); value = Qt.binding(() => adjustment.confirmed) }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true; spacing: 3
            Toggle {
                objectName: "toggle-mute"; implicitWidth: 54; label: qsTr("Coupure")
                onColor: Theme.mute
                checked: !!strip.processing[strip.mixStage]?.mute
                onToggled: v => strip.send(strip.mixStage,"mute",v)
                border.color: mixSheet.highlightedKeys.includes("mute") ? Theme.dspHighlight : activeFocus ? Theme.focusRing : Theme.controlBorder
                HoverHandler { onHoveredChanged: mixSheet.highlightControl("mute",hovered) }
            }
            ActionButton {
                objectName: "button-processing"; implicitWidth: 75; label: qsTr("Traitements")
                Accessible.name: qsTr("Ouvrir les traitements de %1").arg(strip.name)
                onClicked: strip.processingRequested("")
            }
        }
        DspSheetButton {
            id: mixSheet
            dspLibrary: strip.dspLibrary; descriptors: strip.parameters.source?.[strip.mixStage] || ({})
            value: strip.processing[strip.mixStage] || ({}); stage: strip.mixStage
            dspTarget: strip.resource; context: ({width:strip.channelCount,targetLabel:strip.name})
            visible: available
        }
    }
}
