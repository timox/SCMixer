import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../controls"
import SCMixer.Theme
import "../controls/Contract.js" as Contract

// Tranche d'une sortie (Master ou Cue) pour la console : volume (étage mix), vumètres L/R, accès aux
// traitements ; « Copier Master → Cue » sur la tranche Cue. L'affichage suit l'état confirmé.
Rectangle {
    id: strip
    property var client: null
    property var store: null
    property string output: "master"
    signal processingRequested()

    readonly property var value: store ? (output === "master" ? store.master : store.cue) : ({})
    readonly property var meters: store && store.outputMeters[output] ? store.outputMeters[output] : ({})
    readonly property var volume: Contract.field(store ? store.parameters : ({}), "output", "mix", "volume") || ({})

    objectName: "output-strip-" + output
    implicitWidth: 150
    implicitHeight: contentLayout.implicitHeight + 2 * contentLayout.anchors.margins
    color: Theme.outputStrip
    radius: Theme.radiusXl
    border.color: Theme.line

    ColumnLayout {
        id: contentLayout
        anchors.fill: parent
        anchors.margins: 8
        spacing: 6
        RowLayout {
            Text { text: strip.output === "master" ? "Master" : "Cue"; color: Theme.text; font.pixelSize: Theme.fontTitle; font.bold: true }
            ClipIndicator { store: strip.store; output: strip.output }
        }
        Styled.ComboBox {
            objectName: "output-channel-pair-" + strip.output
            Layout.fillWidth: true
            model: ["1/2", "3/4", "5/6", "7/8"]
            currentIndex: Math.max(0, (((strip.store && strip.store.outputChannels[strip.output]) || (strip.output === "master" ? 1 : 3)) - 1) / 2)
            onActivated: function(index) {
                if (strip.client)
                    strip.client.put("/api/outputs/" + strip.output + "/channels", { firstChannel: index * 2 + 1 });
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 6
            Fader {
                objectName: "fader-output-volume"
                Layout.fillHeight: true
                label: strip.volume.label || ""
                enabled: strip.volume.key === "volume"
                from: strip.volume.min !== undefined ? strip.volume.min : 0
                to: strip.volume.max !== undefined ? strip.volume.max : 1
                defaultValue: strip.volume["default"] !== undefined ? strip.volume["default"] : 0
                unit: strip.volume.unit || ""
                confirmedValue: strip.value.mix ? strip.value.mix.volume : 0
                onMoved: function (v) {
                    if (strip.client)
                        strip.client.patchStage("/api/outputs/" + strip.output + "/mix", { volume: v });
                }
            }
            Meter {
                objectName: "meter-left"
                Layout.fillHeight: true
                implicitWidth: 10
                peakDb: strip.meters.left ? strip.meters.left.peakDb : -120
                rmsDb: strip.meters.left ? strip.meters.left.rmsDb : -120
            }
            Meter {
                objectName: "meter-right"
                Layout.fillHeight: true
                implicitWidth: 10
                peakDb: strip.meters.right ? strip.meters.right.peakDb : -120
                rmsDb: strip.meters.right ? strip.meters.right.rmsDb : -120
            }
        }
        ActionButton {
            objectName: "button-processing"
            Layout.fillWidth: true
            label: "Traitements"
            onClicked: strip.processingRequested()
        }
        ActionButton {
            objectName: "button-copy-master"
            Layout.fillWidth: true
            visible: strip.output === "cue"
            label: "Copier Master → Cue"
            onClicked: strip.client.post("/api/outputs/cue/copy-master")
        }
    }
}
