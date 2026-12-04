import "../dsp"
import QtQuick
import SCMixer.Style as Styled
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"
import SCMixer.Theme
import "../controls/Contract.js" as Contract

// Tranche d'une source : réglages courants (mix, gain d'entrée, EQ, transposition) et vumètre.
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
    property var expandedSections: ({})
    property var meterModel: null
    signal processingRequested()
    signal editRequested()
    signal sectionToggled(string sectionId, bool expanded)

    readonly property string mixStage: Contract.mixStage(parameters.source)

    function d(stage, key) { return Contract.field(parameters, "source", stage, key) || ({}); }
    function send(stage, key, v) {
        resource?.setField(stage, key, v);
    }

    objectName: "strip-" + sourceId
    implicitWidth: Math.max(176, liveControls.implicitWidth + 2 * contentLayout.anchors.margins)
    implicitHeight: contentLayout.implicitHeight + 2 * contentLayout.anchors.margins
    color: Theme.sourceStrip
    radius: Theme.radiusXl
    border.color: Theme.line

    ColumnLayout {
        id: contentLayout
        anchors.fill: parent
        anchors.margins: 8
        spacing: 6

        Text {
            Layout.fillWidth: true
            topPadding: 4
            bottomPadding: 4
            text: strip.name
            color: Theme.text
            font.pixelSize: Theme.fontTitle
            font.bold: true
            elide: Text.ElideRight
            MouseArea { anchors.fill: parent; onClicked: strip.editRequested() }
        }
        Text {
            Layout.fillWidth: true
            text: (strip.warnings.length ? "● " : "") + Contract.inputSummary(strip.inputs, true)
            elide: Text.ElideRight
            color: strip.warnings.length ? Theme.stateWarn : Theme.textSecondary
            HoverHandler { id: channelHover }
            Styled.ToolTip.visible: channelHover.hovered
            Styled.ToolTip.text: [text, ...strip.warnings.map(w => w.text)].join("\n")
            font.pixelSize: Theme.fontSmall
        }

        RowLayout {
            id: liveControls
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: volume.implicitHeight
            spacing: 8
            Fader {
                id: volume
                objectName: "fader-volume"
                readonly property var desc: strip.d(strip.mixStage, "volume")
                Layout.fillHeight: true
                display: desc.display || null
                enabled: desc.key === "volume"
                from: desc.min !== undefined ? desc.min : 0
                to: desc.max !== undefined ? desc.max : 1
                defaultValue: desc["default"] !== undefined ? desc["default"] : 0
                unit: desc.unit || ""
                confirmedValue: strip.processing[strip.mixStage] ? strip.processing[strip.mixStage].volume : 0
                onMoved: function (v) { strip.send(strip.mixStage, "volume", v) }
            }
            ListView {
                visible: strip.inputs.length > 0
                Layout.preferredWidth: Math.min(strip.inputs.length * (Theme.graphSectionGap + spacing), Theme.cellWidthDense / 2)
                Layout.fillHeight: true
                clip: true
                orientation: ListView.Horizontal
                model: strip.inputs
                spacing: Theme.radiusHair
                ScrollBar.horizontal: Styled.ScrollBar { policy: ScrollBar.AsNeeded }
                delegate: Meter {
                    required property var modelData
                    height: ListView.view.height
                    width: Theme.graphSectionGap
                    objectName: "meter-" + modelData.id
                    channel: modelData.id
                    meterModel: strip.meterModel
                    HoverHandler { id: pairHover }
                    Styled.ToolTip.visible: pairHover.hovered
                    Styled.ToolTip.text: modelData.displayName + " · " + Contract.inputRange(modelData)
                }
            }
            Meter {
                visible: !strip.inputs.length
                objectName: "meter-source"
                Layout.fillHeight: true
                implicitWidth: 10
                meterModel: strip.meterModel
            }
            ColumnLayout {
                Layout.alignment: Qt.AlignTop
                spacing: 6
                Toggle {
                    objectName: "toggle-mute"
                    label: strip.d(strip.mixStage, "mute").label || "mute"
                    onColor: Theme.mute
                    checked: strip.processing[strip.mixStage] ? strip.processing[strip.mixStage].mute === true : false
                    onToggled: function (v) { strip.send(strip.mixStage, "mute", v) }
                }
                ActionButton {
                    objectName: "button-processing"
                    label: "Traitements"
                    Accessible.name: qsTr("Ouvrir les traitements de %1").arg(strip.name)
                    onClicked: strip.processingRequested()
                }
            }
        }

        Repeater {
            model: Contract.stripSections(strip.parameters.source)
            delegate: ColumnLayout {
                id: section
                required property var modelData
                Layout.fillWidth: true
                spacing: 2
                SectionButton {
                    id: disclosure
                    objectName: "toggle-knobs-" + section.modelData.key
                    Layout.fillWidth: true
                    title: section.modelData.title
                    expanded: strip.expandedSections[section.modelData.key] === true
                    onClicked: strip.sectionToggled(section.modelData.key, !expanded)
                }
                Loader {
                    Layout.fillWidth: true
                    active: disclosure.expanded
                    visible: active
                    sourceComponent: ColumnLayout {
                        id: group
                        spacing: 3
                        readonly property var stages: section.modelData.fields.map(field => field[0])
                            .filter((stage, index, stages) => stages.indexOf(stage) === index)
                        Repeater {
                            model: group.stages
                            delegate: RowLayout {
                                id: stageRow
                                required property string modelData
                                Layout.fillWidth: true
                                spacing: 2
                                Flow {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: Theme.cellWidthDense
                                    Layout.minimumWidth: 0
                                    spacing: 2
                                    Repeater {
                                        model: section.modelData.fields.filter(field => field[0] === stageRow.modelData)
                                        delegate: Knob {
                                            required property var modelData
                                            readonly property var desc: strip.d(modelData[0], modelData[1])
                                            objectName: "knob-" + modelData[0] + "-" + modelData[1]
                                            enabled: desc.key === modelData[1]
                                            dense: true
                                            label: desc.label || modelData[1]
                                            hint: desc.description || ""
                                            dspHighlighted: fiche.highlightedKeys.includes(modelData[1])
                                            descriptor: desc
                                            stageValue: strip.processing[modelData[0]] || ({})
                                            from: desc.min !== undefined ? desc.min : 0
                                            to: desc.max !== undefined ? desc.max : 1
                                            stepSize: desc.step || 0
                                            defaultValue: desc["default"] !== undefined ? desc["default"] : 0
                                            unit: desc.unit || ""
                                            scale: desc.scale || "linear"
                                            confirmedValue: stageValue[modelData[1]] ?? 0
                                            onMoved: function (v) { strip.send(modelData[0], modelData[1], v) }
                                            onHoveredChanged: fiche.highlightControl(modelData[1], hovered)
                                        }
                                    }
                                }
                                DspSheetButton {
                                    dspLibrary: strip.dspLibrary
                                    id: fiche
                                    Layout.alignment: Qt.AlignTop
                                    descriptors: (strip.parameters.source || ({}))[stageRow.modelData] || ({})
                                    value: strip.processing[stageRow.modelData] || ({})
                                    context: ({ width: strip.channelCount, targetLabel: strip.name })
                                    dspTarget: ({scope: "source", targetId: strip.sourceId})
                                    stage: stageRow.modelData
                                    visible: available
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
