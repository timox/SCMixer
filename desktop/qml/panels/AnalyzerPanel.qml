import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../controls"
import "../graphs"
import SCMixer.Theme

ColumnLayout {
    id: panel
    required property var resource
    property var store: null
    property bool connected: false
    property bool expanded: false
    readonly property bool commandPending: resource?.pending || false
    readonly property string errorText: resource?.error || ""
    readonly property var analyzer: resource?.state || ({})
    readonly property var spectrum: resource?.spectrum || ({})
    readonly property bool running: analyzer.state === "running"
    readonly property var bands: analyzer.bandsHz || []
    readonly property var sideHpf: store && store.master ? (store.master.sideHpf || ({})) : ({})
    Connections {
        target: panel.resource
        function onStarted() { panel.expanded = true }
    }
    spacing: 0
    Rectangle {
        Layout.fillWidth: true
        Layout.fillHeight: panel.expanded
        implicitHeight: content.implicitHeight + 8
        color: Theme.panel
        ColumnLayout {
            id: content
            anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 4
            Flow {
                Layout.fillWidth: true
                spacing: 5
                SectionButton {
                    objectName: "ana-toggle"
                    title: qsTr("Spectre")
                    expanded: panel.expanded
                    onClicked: panel.expanded = !panel.expanded
                }
                Button {
                    objectName: "ana-acquisition"
                    text: panel.running ? qsTr("Arrêter l’analyse") : qsTr("Démarrer l’analyse")
                    enabled: !panel.commandPending && panel.connected && panel.store && panel.store.engine.status === "running"
                    onClicked: panel.running ? panel.resource.stop() : panel.resource.start()
                }
            }
            Flow {
                visible: panel.expanded
                Layout.fillWidth: true
                spacing: 6
                Styled.ComboBox {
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
                    color: Theme.dim; font.pixelSize: Theme.fontSmall
                    text: panel.running ? "Tiers d’octave · 15 Hz" : "Analyse arrêtée"
                }
            }
            ErrorBanner { objectName: "ana-error"; Layout.fillWidth: true; text: panel.errorText; onDismissed: panel.resource.dismissError() }
            SpectrumGraph {
                objectName: "ana-graph"
                visible: panel.expanded
                Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredHeight: 160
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
