import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../dsp"
import "../controls"
import SCMixer.Theme
import "../controls/Contract.js" as Contract

// Tranche d'une sortie (Master ou Cue) pour la console : volume (étage mix), vumètres L/R, accès aux
// traitements ; « Copier Master → Cue » sur la tranche Cue. L'affichage suit l'état confirmé.
Rectangle {
    id: strip
    property var dspLibrary: null
    required property var resource
    property var store: null
    property string output: "master"
    signal processingRequested(string stage)

    readonly property var value: store ? (output === "master" ? store.master : store.cue) : ({})
    readonly property var meterModel: store?.meterModel(output) ?? null
    readonly property string mixStage: Contract.mixStage(store?.parameters.output)
    readonly property var volume: Contract.field(store ? store.parameters : ({}), "output", mixStage, "volume") || ({})

    objectName: "output-strip-" + output
    implicitWidth: Theme.outputStripWidth
    implicitHeight: contentLayout.implicitHeight + 2 * contentLayout.anchors.margins
    color: Theme.bgSurface
    radius: Theme.radiusCard
    border.color: Theme.borderStrong

    ColumnLayout {
        id: contentLayout
        anchors.fill: parent
        anchors.margins: 8
        spacing: Theme.density === "compact" ? 6 : 8
        RowLayout {
            Text { text: strip.output === "master" ? "Master" : "Cue"; color: Theme.textPrimary; font.pixelSize: Theme.fontTitle; font.weight: Font.DemiBold }
            ClipIndicator { store: strip.store; output: strip.output }
        }
        Styled.ComboBox {
            objectName: "output-channel-pair-" + strip.output
            Layout.fillWidth: true
            model: ["1/2", "3/4", "5/6", "7/8"]
            currentIndex: strip.store?.outputChannels[strip.output] ? (strip.store.outputChannels[strip.output] - 1) / 2 : -1
            onActivated: function(index) {
                strip.resource?.setFirstChannel(index * 2 + 1);
            }
        }
        StripLevels {
            dspView: mixSheet
            Layout.fillWidth: true; Layout.fillHeight: true
            faderName: "fader-output-volume"
            descriptor: strip.volume; value: strip.value[strip.mixStage]; meterModel: strip.meterModel
            channels: [{id:"left",displayName:qsTr("Gauche")},{id:"right",displayName:qsTr("Droite")}]
            onMoved: v => strip.resource?.setField(strip.mixStage,"volume",v)
        }
        GridLayout {
            columns: 2; Layout.fillWidth: true
            Repeater {
                model: ["peakDb","rmsDb"]
                delegate: RowLayout {
                    id: reading
                    required property string modelData
                    Layout.columnSpan: 2; Layout.fillWidth: true
                    Repeater {
                        model: ["left","right"]
                        delegate: Text {
                            required property string modelData
                            readonly property var db: strip.meterModel?.levels[modelData]?.[reading.modelData]
                            Layout.fillWidth: true
                            objectName: reading.modelData + "-" + modelData
                            text: (reading.modelData === "peakDb" ? qsTr("Crête") : "RMS") + (modelData === "left" ? " G " : " D ")
                                  + (Number.isFinite(db) && db >= -60 ? db.toLocaleString(Qt.locale(),"f",1) : "—")
                            color: db > -1 ? Theme.stateDangerText : Theme.textSecondary
                            font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal
                        }
                    }
                }
            }
        }
        StripChainMap {
            Layout.fillWidth: true; resource: strip.resource; settings: strip.value
            onPicked: stage => strip.processingRequested(stage)
        }
        RowLayout {
            Layout.fillWidth: true
            ActionButton {
                objectName: "button-processing"; Layout.fillWidth: true
                label: qsTr("Traitements")
                onClicked: strip.processingRequested("")
            }
            DspSheetButton {
                id: mixSheet
                dspLibrary: strip.dspLibrary; descriptors: strip.store?.parameters.output?.[strip.mixStage] || ({})
                value: strip.value[strip.mixStage] || ({}); stage: strip.mixStage; dspTarget: strip.resource
                context: ({width:2,targetLabel:strip.output}); visible: available
            }
        }
        ActionButton {
            objectName: "button-copy-master"
            Layout.fillWidth: true
            visible: strip.output === "cue"
            label: "Copier Master → Cue"
            onClicked: strip.resource?.copyMasterToCue()
        }
    }
}
