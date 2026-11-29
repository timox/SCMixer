import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../controls"
import "../graphs"
import "../controls/Theme.js" as Theme

ColumnLayout {
    id: panel
    property var client: null
    property var store: null
    property bool connected: false
    property bool expanded: false
    property bool startRequested: false
    property string errorText: ""
    readonly property var analyzer: store && store.analyzer ? store.analyzer : ({})
    readonly property var spectrum: store && store.masterSpectrum ? store.masterSpectrum : ({})
    readonly property bool running: analyzer.state === "running"
    readonly property var bands: analyzer.bandsHz || []
    readonly property var sideHpf: store && store.master ? (store.master.sideHpf || ({})) : ({})
    function command(action) {
        errorText = "";
        startRequested = action === "start";
        client.post("/api/analyzer/" + action, {});
    }
    function toggle() {
        if (expanded) { expanded = false; if (running || startRequested) command("stop"); }
        else { expanded = true; if (!running) command("start"); }
    }
    Connections {
        target: panel.store
        ignoreUnknownSignals: true
        function onAnalyzerChanged() { panel.startRequested = false; }
    }
    Connections {
        target: panel.client
        ignoreUnknownSignals: true
        function onRequestFailed(method, path, code, message) {
            if (path.indexOf("/api/analyzer") === 0) panel.errorText = message;
        }
    }
    spacing: 0
    Rectangle {
        Layout.fillWidth: true; implicitHeight: panel.expanded ? 224 : 34
        color: Theme.panel
        ColumnLayout {
            anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 4
            RowLayout {
                Layout.fillWidth: true; implicitHeight: 32
                ActionButton {
                    objectName: "ana-toggle"
                    label: panel.expanded ? "Masquer le spectre" : "Spectre Master"
                    enabled: panel.connected && panel.store && panel.store.engine.status === "running"
                    onClicked: panel.toggle()
                }
                ComboBox {
                    objectName: "ana-view"
                    id: panelMode
                    visible: panel.expanded
                    model: ["M/S", "G/D"]
                }
                Text {
                    visible: panel.expanded; color: Theme.accent; font.pixelSize: Theme.fontSmall
                    text: panelMode.currentIndex === 0 ? "M · centre" : "G · gauche"
                }
                Text {
                    visible: panel.expanded; color: Theme.bandHigh; font.pixelSize: Theme.fontSmall
                    text: panelMode.currentIndex === 0 ? "S · côtés" : "D · droite"
                }
                Text {
                    Layout.fillWidth: true; color: Theme.dim; font.pixelSize: Theme.fontSmall
                    text: panel.running ? "Tiers d’octave · 15 Hz" : "Analyse arrêtée"
                }
                Text { objectName: "ana-error"; color: Theme.mute; text: panel.errorText; font.pixelSize: Theme.fontSmall }
            }
            SpectrumGraph {
                objectName: "ana-graph"
                visible: panel.expanded
                Layout.fillWidth: true; Layout.fillHeight: true
                bandsHz: panel.bands
                markerHz: panelMode.currentIndex === 0 && panel.sideHpf.enabled ? (panel.sideHpf.hz || 0) : 0
                markerLabel: "Side HPF " + Math.round(panel.sideHpf.hz || 0) + " Hz"
                emptyText: panel.spectrum.mid && panel.spectrum.mid.length === panel.bands.length ? ""
                         : panel.running ? "En attente des mesures…" : "Analyse arrêtée"
                series: {
                    var useMs = panelMode.currentIndex === 0;
                    return [
                        { values: panel.spectrum[useMs ? "mid" : "left"] || [], color: Theme.accent },
                        { values: panel.spectrum[useMs ? "side" : "right"] || [], color: Theme.bandHigh }
                    ];
                }
            }
        }
    }
}
