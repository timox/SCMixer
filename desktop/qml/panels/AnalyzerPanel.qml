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
    property bool disclosure: true
    property bool expanded: true
    readonly property bool commandPending: resource?.pending || false
    readonly property string errorText: resource?.error || ""
    readonly property var analyzer: resource?.state || ({})
    readonly property var spectrum: resource?.spectrum || ({})
    readonly property bool running: analyzer.state === "running"
    readonly property var bands: analyzer.bandsHz || []
    readonly property var sideHpf: store && store.master ? (store.master.sideHpf || ({})) : ({})
    property var held: ({})
    function recordPeaks() {
        if (!running) { held = ({}); return }
        const next = {}
        for (const key of ["mid", "left"]) {
            const values = spectrum[key] || []
            const old = held[key] || []
            next[key] = values.map((value, i) => Number.isFinite(value) ? Math.max(old[i] ?? -Infinity, value) : old[i])
        }
        held = next
    }
    onSpectrumChanged: recordPeaks()
    onRunningChanged: { held = ({}); if (running) recordPeaks() }
    Connections {
        target: panel.resource
        function onStarted() { panel.expanded = true }
    }
    spacing: 0
    Rectangle {
        Layout.fillWidth: true
        Layout.fillHeight: panel.expanded
        implicitHeight: content.implicitHeight + 8
        color: Theme.bgSurface
        ColumnLayout {
            id: content
            anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 4
            GridLayout {
                Layout.fillWidth: true
                columns: width < 355 ? 2 : 4
                columnSpacing: Theme.graphControlGap
                SectionButton {
                    objectName: "ana-toggle"
                    visible: panel.disclosure
                    title: qsTr("Spectre")
                    expanded: panel.expanded
                    onClicked: panel.expanded = !panel.expanded
                }
                ActionButton {
                    objectName: "ana-acquisition"
                    checked: panel.running
                    visible: panel.running || panel.disclosure
                    text: panel.running ? qsTr("Analyse ●") : qsTr("Démarrer l’analyse")
                    enabled: !panel.commandPending && panel.connected && panel.store && panel.store.engine.status === "running"
                    Accessible.name: panel.running ? qsTr("Arrêter l’analyse") : text
                    onClicked: panel.running ? panel.resource.stop() : panel.resource.start()
                }
                Row {
                    id: panelMode
                    visible: panel.expanded && panel.running
                    objectName: "ana-view"
                    property int currentIndex: 0
                    Repeater {
                        model: ["M / S", "G / D"]
                        ActionButton {
                            required property int index
                            required property string modelData
                            label: modelData
                            checked: panelMode.currentIndex === index
                            onClicked: panelMode.currentIndex = index
                        }
                    }
                }
                Text {
                    visible: panel.expanded && panel.running
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignRight
                    color: Theme.textSecondary; font.pixelSize: Theme.fontSmall
                    text: panel.running && panel.analyzer.rateHz ? qsTr("Tiers d’octave · %1 Hz").arg(panel.analyzer.rateHz) : ""
                }
            }
            Flow {
                visible: panel.expanded && panel.running
                Layout.fillWidth: true
                spacing: 6
                Text {
                    visible: panel.expanded; color: Theme.accent; font.pixelSize: Theme.fontSmall
                    text: panelMode.currentIndex === 0 ? "▮ M · centre" : "▮ G · gauche"
                }
                Text {
                    visible: panel.expanded; color: Theme.bandHigh; font.pixelSize: Theme.fontSmall
                    text: panelMode.currentIndex === 0 ? "━ S · côtés" : "━ D · droite"
                }
                Text {
                    color: Theme.textSecondary; font.pixelSize: Theme.fontSmall
                    text: qsTr("─ Crête maintenue")
                }
            }
            ErrorBanner { objectName: "ana-error"; Layout.fillWidth: true; text: panel.errorText; onDismissed: panel.resource.dismissError() }
            SpectrumGraph {
                objectName: "ana-graph"
                visible: panel.expanded
                Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredHeight: 160
                ticksHz: [31, 125, 500, 2000, 8000, 16000]
                bandsHz: panel.bands
                markerHz: panelMode.currentIndex === 0 && panel.sideHpf.enabled ? (panel.sideHpf.hz || 0) : 0
                markerLabel: "Side HPF " + Math.round(panel.sideHpf.hz || 0) + " Hz"
                emptyText: panel.running && panel.bands.length && panel.spectrum.mid?.length === panel.bands.length ? ""
                         : panel.running ? "En attente des mesures…" : "Analyse arrêtée"
                ActionButton {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.verticalCenterOffset: height
                    visible: !panel.disclosure && !panel.running && panel.connected && panel.store?.engine.status === "running"
                    label: qsTr("Démarrer l’analyse")
                    enabled: !panel.commandPending
                    onClicked: panel.resource?.start()
                }
                series: {
                    if (!panel.running) return [];
                    var useMs = panelMode.currentIndex === 0;
                    return [
                        { values: panel.spectrum[useMs ? "mid" : "left"] || [], color: Theme.accent, bars: true, peaks: panel.held[useMs ? "mid" : "left"] || [] },
                        { values: panel.spectrum[useMs ? "side" : "right"] || [], color: Theme.bandHigh }
                    ];
                }
            }
        }
    }
}
