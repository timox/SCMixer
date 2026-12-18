pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"
import "../dsp"

ColumnLayout {
    id: panel
    required property var controller
    readonly property var frame: controller.beatFrame
    readonly property bool locked: controller.beatActive || controller.beatPending
    readonly property string point: controller.beatPoint
    readonly property var owner: controller.rowOf(point.split("@")[0])?.owner
    readonly property int channels: owner?.width ?? 0
    readonly property var ranges: {
        const choices = []
        for (let i = 1; i <= channels; ++i) {
            choices.push({label:String(i), key:i + ":1"})
            if (i < channels) choices.push({label:i + "–" + (i+1), key:i + ":2"})
        }
        return choices
    }
    property var ports: []
    property string portError: ""
    onPointChanged: range.currentIndex = -1
    function channelText(point) {
        const parts = point.split("#")[1].split(":")
        return controller.channelRange(Number(parts[0]),Number(parts[1]))
    }
    function refreshPorts() {
        const connection = controller.epoch
        ports = []
        portError = ""
        controller.resources.beatPorts(panel, (data,error) => {
            if (controller.epoch !== connection) return
            portError = error || ""
            ports = Array.from(data?.ports || [])
            output.currentIndex = 0
        })
    }
    RowLayout {
        Layout.fillWidth: true
        Label {
            Layout.fillWidth: true
            text: qsTr("Détection de tempo")
            font.pixelSize: Theme.fontTitle
            color: Theme.textPrimary
            wrapMode: Text.Wrap
        }
        DspSheetButton {
            objectName: "beat-sheet"
            stage: "mx_laneBeat_{width}"
            descriptors: panel.controller.parameters?.internalSynthDefs?.[stage] || ({})
            visible: available
            dspLibrary: panel.controller.dspLibrary
            dspTarget: ({scope:"synthdef", targetId:""})
            context: ({width:Number((panel.frame?.point?.split("#")[1] || panel.ranges[range.currentIndex]?.key || "").split(":")[1]) || undefined,
                       targetLabel:panel.owner?.name || ""})
        }
    }
    Label {
        Layout.fillWidth: true
        text: panel.controller.beatLabel + (panel.frame?.lost ? (panel.frame.sending ? qsTr(" · maintien") : qsTr(" · pause")) : panel.frame?.manual ? qsTr(" · grille confirmée") : panel.frame?.review ? qsTr(" · à confirmer") : panel.frame?.sending ? qsTr(" · synchronisé") : "")
        color: panel.frame?.lost ? Theme.warn : Theme.textPrimary
        wrapMode: Text.Wrap
    }
    BeatGrid {
        controller: panel.controller
        visible: panel.controller.beatActive && panel.frame?.mode !== "follow"
        Layout.fillWidth: true
    }
    Label {
        visible: panel.controller.beatActive
        text: !panel.frame ? "" : [
            panel.frame.mode === "audio" ? qsTr("Autonome") : (panel.frame.mode === "publish" ? qsTr("Pilotage Link") : qsTr("Suivi Link")) + qsTr(" · %1 pair(s)").arg(panel.frame.peers ?? 0),
            panel.frame.mode === "follow" ? "" : qsTr("Canaux %1").arg(panel.channelText(panel.frame.point)),
            panel.frame.port < 0 ? qsTr("Sans MIDI") : qsTr("MIDI Clock · %1").arg(panel.ports[panel.frame.port] || (panel.frame.port + 1))
        ].filter(Boolean).join(" · ")
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        color: Theme.textPrimary
    }
    ColumnLayout {
        Layout.fillWidth: true
        visible: !panel.controller.beatActive
        enabled: !panel.locked
        Label { text: qsTr("Source du tempo"); color: Theme.textPrimary }
        Styled.ComboBox {
            id: mode
            objectName: "beat-mode"
            Layout.fillWidth: true
            model: [qsTr("Audio · autonome"), qsTr("Audio · piloter Link"), qsTr("Suivre Link")]
        }
        Label {
            visible: mode.currentIndex !== 2
            text: qsTr("Canaux à analyser")
            color: Theme.textPrimary
        }
        Styled.ComboBox {
            id: range
            objectName: "beat-range"
            visible: mode.currentIndex !== 2
            Layout.fillWidth: true
            model: panel.ranges
            textRole: "label"
            currentIndex: -1
            displayText: currentIndex < 0 ? qsTr("Choisir un canal ou une paire…") : currentText
        }
        Label { visible: mode.currentIndex !== 2; text: qsTr("Perte du signal · MIDI Clock"); color: Theme.textPrimary }
        Styled.ComboBox {
            id: loss
            objectName: "beat-loss"
            Layout.fillWidth: true
            visible: mode.currentIndex !== 2
            model: [qsTr("Garder le dernier tempo"), qsTr("Suspendre les impulsions")]
            currentIndex: -1
            displayText: currentIndex < 0 ? qsTr("Choisir le comportement…") : currentText
        }
        Styled.ComboBox {
            id: review
            objectName: "beat-review"
            visible: mode.currentIndex !== 2
            Layout.fillWidth: true
            model: [qsTr("Tempo fixe automatique"), qsTr("Attendre la confirmation A et B")]
        }
        RowLayout {
            Label { text: qsTr("MIDI Clock"); color: Theme.textPrimary }
            ActionButton {
                text: qsTr("Lister les sorties")
                enabled: panel.controller.running && panel.controller.connected
                onClicked: panel.refreshPorts()
            }
        }
        Styled.ComboBox {
            id: output
            objectName: "beat-port"
            Layout.fillWidth: true
            model: [qsTr("Sans sortie MIDI")].concat(panel.ports)
        }
        Label {
            Layout.fillWidth: true
            visible: text.length > 0
            text: panel.portError
            color: Theme.warn
            wrapMode: Text.Wrap
        }
        Label {
            visible: mode.currentIndex === 1
            text: qsTr("La grille fixe pilotera le tempo de la session Link. En cas de perte, Link continue sans nouvel envoi de tempo.")
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            color: Theme.warn
        }
        ActionButton {
            objectName: "beat-start"
            text: mode.currentIndex === 1 ? qsTr("Activer le pilotage Link") : mode.currentIndex === 2 ? qsTr("Rejoindre Link") : qsTr("Démarrer la détection")
            enabled: panel.controller.editable && !!panel.owner && (mode.currentIndex === 2 || (range.currentIndex >= 0 && loss.currentIndex >= 0))
            onClicked: panel.controller.applyBeat({
                mode: ["audio","publish","follow"][mode.currentIndex],
                point: panel.point + "#" + (mode.currentIndex === 2 ? "1:1" : panel.ranges[range.currentIndex].key),
                review: mode.currentIndex !== 2 && review.currentIndex === 1, port: output.currentIndex - 1, loss: loss.currentIndex === 0 ? "hold" : "pause"
            })
        }
    }
    ActionButton {
        objectName: "beat-stop"
        visible: panel.controller.beatActive
        enabled: !panel.controller.beatPending
        text: qsTr("Arrêter et déconnecter")
        onClicked: panel.controller.applyBeat({mode:"off"})
    }
    Label {
        Layout.fillWidth: true
        visible: text.length > 0
        text: panel.controller.beatError
        wrapMode: Text.Wrap
        color: Theme.warn
    }
    ActionButton {
        enabled: !panel.locked
        text: qsTr("Retirer le bloc")
        onClicked: {
            panel.controller.beatSelected = false
            panel.controller.beatPoint = ""
        }
    }
}
