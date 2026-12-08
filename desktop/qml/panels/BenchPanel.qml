import QtQuick
import QtQuick.Layouts
import "../controls"
import SCMixer.Theme
import "../controls/Contract.js" as Contract

// Bancs de mesure : compresseur trois bandes (3 s sur signal interne) et banc EQ (bruit rose à la place de
// Master). L'état du banc EQ est relu dans l'API ; ses réglages viennent du catalogue (bench.eq).
Rectangle {
    id: bench
    required property var resource
    property var parameters: ({})
    readonly property var eqState: resource?.eqState || ({})
    readonly property var compressorResult: resource?.compressorResult || ({})
    readonly property var eqStage: Contract.stage(parameters, "bench", "eq")
    color: Theme.bgSurface
    radius: Theme.radiusCard
    border.color: Theme.borderStrong
    implicitHeight: layout.implicitHeight + 20

    ColumnLayout {
        id: layout
        x: 10; y: 10
        width: parent.width - 20
        spacing: 8
        Text { text: "BANCS DE MESURE"; color: Theme.textSecondary; font.pixelSize: Theme.fontCaption; font.letterSpacing: 1 }
        ErrorBanner { Layout.fillWidth: true; text: bench.resource?.error || ""; onDismissed: bench.resource.dismissError() }

        RowLayout {
            Layout.fillWidth: true
            Toggle {
                objectName: "button-compressor-bench"
                label: bench.resource?.compressorRunning ? "Mesure en cours (3 s)…" : "Banc compresseur"
                enabled: !!bench.resource && !bench.resource.compressorRunning
                onToggled: bench.resource.runCompressor()
            }
            Text { Layout.fillWidth: true; wrapMode: Text.Wrap; text: "Signal interne, jamais envoyé vers Master ni Cue."; color: Theme.textSecondary; font.pixelSize: Theme.fontSmall }
        }
        Repeater {
            model: bench.compressorResult.cases || []
            delegate: Text {
                required property var modelData
                text: "Cas « " + modelData.case + " » : crête " + (modelData.peakDb === null ? "—" : modelData.peakDb.toFixed(1) + " dBFS")
                      + ", RMS " + (modelData.rmsDb === null ? "—" : modelData.rmsDb.toFixed(1) + " dBFS")
                color: Theme.textPrimary
                font.pixelSize: Theme.fontSmall
            }
        }
        Text {
            visible: !!bench.compressorResult.status
            text: bench.compressorResult ? "Résultat : " + bench.compressorResult.status : ""
            color: Theme.textSecondary
            font.pixelSize: Theme.fontSmall
        }

        RowLayout {
            Layout.fillWidth: true
            Toggle {
                objectName: "button-eq-bench"
                label: bench.eqState.running ? "Arrêter le banc EQ" : "Démarrer le banc EQ"
                checked: !!bench.eqState.running
                enabled: !!bench.resource
                onToggled: bench.eqState.running ? bench.resource.stopEq() : bench.resource.startEq()
            }
            Text { Layout.fillWidth: true; wrapMode: Text.Wrap; text: "Le banc EQ remplace Master par un bruit rose traité."; color: Theme.warn; font.pixelSize: Theme.fontSmall }
        }
        Flow {
            Layout.fillWidth: true
            spacing: 6
            enabled: !!bench.eqState.running
            Repeater {
                model: bench.eqStage.fields
                delegate: ParameterControl {
                    required property var modelData
                    descriptor: modelData
                    confirmedValue: bench.eqState.running
                                    ? (modelData.key === "method" ? bench.eqState.method : bench.eqState.parameters[modelData.key])
                                    : modelData["default"]
                    onEdited: function (v) { bench.resource.setEq(modelData.key, v) }
                }
            }
        }
    }
}
