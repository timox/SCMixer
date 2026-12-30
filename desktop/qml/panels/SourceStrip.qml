import "../dsp"
import QtQuick
import SCMixer.Style as Styled
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"
import SCMixer.Theme
import "../controls/Contract.js" as Contract

// Tranche source en carte (maquette 01-mixage) : en-tête (pastille, nom, canaux), méta-ligne des entrées,
// mini-chaîne, fader et mètres, champs gain et crête, curseurs Pano et Cue, pied Coupure, Couloirs et Fiche.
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
    // Source fichier : { path, playing, loop } confirmé par le moteur ; null pour une source TimoxVasio.
    property var file: null
    // Commandes de source (Sources) : lecture, pause et retour au début d'une source fichier.
    property var sourceCommands: null
    property string fileError: ""
    property var warnings: []
    property int channelCount: 0
    property var processing: ({})
    property var meterModel: null
    signal processingRequested(string stage)
    signal editRequested()
    property var monitor: null
    signal soloRequested(bool on)

    readonly property string mixStage: Contract.mixStage(parameters.source)

    function d(stage, key) { return Contract.field(parameters, "source", stage, key) || ({}); }
    function send(stage, key, v) {
        resource?.setField(stage, key, v);
    }

    objectName: "strip-" + sourceId
    implicitWidth: Theme.sourceStripWidth
    implicitHeight: contentLayout.implicitHeight + 2 * contentLayout.anchors.margins
    readonly property real minimumContentHeight: contentLayout.Layout.minimumHeight + 2 * contentLayout.anchors.margins
    color: Theme.bgSurface
    radius: Theme.radiusCard
    border.color: Theme.borderStrong

    ColumnLayout {
        id: contentLayout
        anchors.fill: parent
        anchors.margins: Theme.space3
        spacing: Theme.space2

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.space2
            ActionButton {
                objectName: "edit-source"
                text: "✎"
                variant: "subtle"
                Accessible.name: qsTr("Modifier la source %1").arg(strip.name)
                Styled.ToolTip.visible: hovered || visualFocus
                Styled.ToolTip.text: Accessible.name
                onClicked: strip.editRequested()
            }
            Text {
                Layout.fillWidth: true
                text: strip.name
                color: Theme.textStrong
                font.pixelSize: Theme.fontNormal
                font.weight: Font.DemiBold
                elide: Text.ElideRight
                AbstractButton {
                    objectName: "button-processing"
                    Accessible.role: Accessible.Button
                    anchors.fill: parent
                    Accessible.name: qsTr("Cadrer le couloir de %1").arg(strip.name)
                    background: Rectangle { color: "transparent"; border.color: parent.visualFocus ? Theme.focusRing : "transparent" }
                    Styled.ToolTip.visible: hovered || visualFocus
                    Styled.ToolTip.text: strip.name + " · " + strip.sourceId
                    onClicked: strip.processingRequested("")
                }
            }
            Badge {
                visible: strip.channelCount > 0 && strip.width >= 190
                tone: "source"
                text: qsTr("%1 ch").arg(strip.channelCount)
                Accessible.name: strip.channelCount === 1 ? qsTr("1 canal") : qsTr("%1 canaux").arg(strip.channelCount)
            }
        }
        // Méta-ligne (audit V-03) : première entrée et nombre d'entrées en plus ; liste complète et identifiant en infobulle.
        Text {
            Layout.fillWidth: true
            text: (strip.warnings.length ? "● " : "")
                  + (strip.file ? qsTr("Fichier · %1").arg(strip.file.path.split(/[\\/]/).pop())
                     : strip.inputs.length ? qsTr("Entrées %1").arg(Contract.inputRange(strip.inputs[0])) + (strip.inputs.length > 1 ? " + " + (strip.inputs.length - 1) : "") : "—")
            elide: Text.ElideRight
            color: strip.warnings.length ? Theme.warn : Theme.textMuted
            HoverHandler { id: channelHover }
            Styled.ToolTip.visible: channelHover.hovered
            Styled.ToolTip.text: [strip.sourceId + " · " + (strip.file ? strip.file.path : Contract.inputSummary(strip.inputs, true)), ...strip.warnings.map(w => w.text)].join("\n")
            font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal
        }
        // Source fichier : lecture et retour au début. L'état affiché est celui confirmé par le moteur.
        RowLayout {
            objectName: "strip-file-transport"
            visible: !!strip.file
            Layout.fillWidth: true
            spacing: Theme.space2
            // Fiche DSP du lecteur de fichier (VDiskIn) : la prise d'une source fichier n'est pas SoundIn.
            DspSheetButton {
                id: fileSheet
                objectName: "strip-file-sheet"
                stage: "mx_laneFile_{width}"
                dspLibrary: strip.dspLibrary
                descriptors: strip.parameters.internalSynthDefs?.[stage] || ({})
                value: strip.file ? ({path: strip.file.path, playing: strip.file.playing, loop: strip.file.loop, replace: true, levelDb: 0}) : ({})
                dspTarget: ({scope: "synthdef", targetId: ""})
                context: ({width: strip.channelCount, targetLabel: strip.name})
                visible: available
            }
            ActionButton {
                objectName: "strip-file-play"
                label: strip.file?.playing ? qsTr("Pause") : qsTr("Lecture")
                enabled: !!strip.sourceCommands
                checked: fileSheet.highlightedKeys.includes("playing")
                HoverHandler {
                    onHoveredChanged: fileSheet.highlightControl("playing", hovered)
                }
                onClicked: {
                    strip.fileError = "";
                    strip.sourceCommands.save(strip.sourceId, {file: {playing: !strip.file.playing}}, strip,
                                              (ok, message) => strip.fileError = ok ? "" : message);
                }
            }
            ActionButton {
                objectName: "strip-file-restart"
                label: qsTr("Au début")
                Accessible.name: qsTr("Revenir au début du fichier")
                enabled: !!strip.sourceCommands
                onClicked: {
                    strip.fileError = "";
                    strip.sourceCommands.restartFile(strip.sourceId, strip,
                                                     (ok, message) => strip.fileError = ok ? "" : message);
                }
            }
        }
        Text {
            visible: strip.fileError !== ""
            Layout.fillWidth: true
            text: strip.fileError
            color: Theme.warn
            wrapMode: Text.Wrap
            font.pixelSize: Theme.fontSmall
        }

        StripChainMap {
            Layout.fillWidth: true
            resource: strip.resource; settings: strip.processing
            onPicked: stage => strip.processingRequested(stage)
        }
        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderHairline }
        StripLevels {
            dspView: mixSheet
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredHeight: 125
            faderName: "fader-volume"
            descriptor: strip.d(strip.mixStage,"volume")
            value: strip.processing[strip.mixStage]
            meterModel: strip.meterModel
            peakDb: strip.meterModel?.levels.source?.peakDb
            channels: strip.inputs.length ? strip.inputs : [{id:"source"}]
            onMoved: v => strip.send(strip.mixStage,"volume",v)
        }
        GridLayout {
            Layout.fillWidth: true
            columns: 3
            columnSpacing: Theme.space2
            rowSpacing: Theme.space1
            Repeater {
                model: ["balance","cue"]
                delegate: Text {
                    required property string modelData
                    required property int index
                    Layout.row: index; Layout.column: 0
                    visible: !!strip.d(strip.mixStage,modelData).key
                    text: modelData === "balance" ? qsTr("Pano") : qsTr("Cue")
                    color: Theme.textSecondary
                    font.pixelSize: Theme.fontCaption
                    Accessible.ignored: true
                }
            }
            Repeater {
                model: ["balance","cue"]
                delegate: Styled.Slider {
                    id: slider
                    required property string modelData
                    required property int index
                    readonly property var desc: strip.d(strip.mixStage,modelData)
                    readonly property real confirmed: strip.processing[strip.mixStage]?.[modelData] ?? 0
                    Layout.row: index; Layout.column: 1
                    Layout.fillWidth: true; Layout.minimumWidth: 0
                    objectName: "strip-" + modelData
                    visible: !!desc.key
                    Accessible.name: desc.label || modelData
                    Accessible.description: valueText.itemAt(index)?.text ?? ""
                    from: desc.min ?? 0; to: desc.max ?? 1; stepSize: desc.step ?? 0
                    value: confirmed
                    hoverEnabled: true
                    onHoveredChanged: mixSheet.highlightControl(modelData,hovered)
                    Rectangle {
                        anchors.fill: parent; color: "transparent"; radius: Theme.radiusSmall
                        border.color: Theme.dspHighlight; visible: mixSheet.highlightedKeys.includes(slider.modelData)
                    }
                    onMoved: { strip.send(strip.mixStage, modelData, value); value = Qt.binding(() => confirmed) }
                }
            }
            Repeater {
                id: valueText
                model: ["balance","cue"]
                delegate: Text {
                    required property string modelData
                    required property int index
                    readonly property real confirmed: strip.processing[strip.mixStage]?.[modelData] ?? 0
                    readonly property int percent: Math.round((confirmed * 2 - 1) * 100)
                    Layout.row: index; Layout.column: 2
                    Layout.alignment: Qt.AlignRight
                    visible: !!strip.d(strip.mixStage,modelData).key
                    text: modelData === "cue" ? qsTr("%1 %").arg(Math.round(confirmed * 100))
                        : percent < 0 ? qsTr("G %1 %").arg(-percent) : percent > 0 ? qsTr("D %1 %").arg(percent) : qsTr("Centre")
                    color: Theme.textPrimary
                    font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal
                    Accessible.ignored: true
                }
            }
        }
        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderHairline }
        RowLayout {
            Layout.fillWidth: true; spacing: Theme.space1
            Toggle {
                objectName: "toggle-mute"; label: "M"
                Accessible.name: qsTr("Coupure · %1").arg(strip.name)
                hint: Accessible.name
                Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.minimumWidth: 0
                onColor: Theme.mute
                checked: !!strip.processing[strip.mixStage]?.mute
                onToggled: v => strip.send(strip.mixStage,"mute",v)
                border.color: mixSheet.highlightedKeys.includes("mute") ? Theme.dspHighlight : activeFocus ? Theme.focusRing : Theme.controlBorder
                HoverHandler { onHoveredChanged: mixSheet.highlightControl("mute",hovered) }
            }
            Toggle {
                objectName: "toggle-solo"; label: "S"
                Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.minimumWidth: 0
                Accessible.name: qsTr("Solo · %1").arg(strip.name)
                hint: Accessible.name
                enabled: !!strip.monitor?.canSolo
                checked: !!strip.monitor?.solo
                onToggled: on => strip.soloRequested(on)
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
}
