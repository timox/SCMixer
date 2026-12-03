import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"
import "../panels"
import SCMixer.Theme

// Onglet Moteur : cycle de vie, horloge audio (lue sur TimoxVasio, non réglable ici), indicateurs
// d'exécution, arbre des nœuds et bancs de mesure.
Item {
    id: tab
    property var nodeTree: null
    property var benches: null
    property var client: null
    property var store: null
    property string errorText: ""

    readonly property var engine: store ? store.engine : ({})
    readonly property string status: engine.status || ""
    readonly property var statusLabels: ({ stopped: "arrêté", starting: "démarrage", waitingTimox: "attente TimoxVasio",
                                           restoring: "restauration", running: "en marche", stopping: "arrêt en cours", failed: "en échec" })
    readonly property var runtime: store ? store.runtime : ({})
    readonly property bool canStart: status === "stopped" || status === "failed"
    readonly property bool canStop: status === "running" || status === "waitingTimox"
    property alias startButton: startButton
    property alias stopButton: stopButton
    property alias restartButton: restartButton
    property alias clockText: clock.text

    function lifecycle(action) { errorText = ""; client.post("/api/engine/" + action); }
    function runtimeLine(label, value, unit) {
        if (value === undefined || value === null)
            return "";
        var text = typeof value === "number" && !Number.isInteger(value) ? value.toFixed(1) : value;
        return label + " : " + text + (unit ? " " + unit : "");
    }

    Connections {
        target: tab.client
        ignoreUnknownSignals: true
        function onRequestFailed(method, path, code, message) {
            if (path.indexOf("/api/engine") === 0)
                tab.errorText = message;
        }
    }

    ScrollView {
        id: viewport
        objectName: "engine-scroll"
        anchors.fill: parent
        anchors.margins: 10
        clip: true
        contentWidth: availableWidth
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

        GridLayout {
            objectName: "engine-sections"
            width: viewport.availableWidth
            height: Math.max(viewport.availableHeight, implicitHeight)
            columns: width >= 820 ? 2 : 1
            columnSpacing: 12
            rowSpacing: 8

            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.preferredWidth: 520
                Layout.fillHeight: true
                spacing: 8

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: lifeColumn.implicitHeight + 20
                    color: Theme.panel; radius: Theme.radiusXl; border.color: Theme.line
                    ColumnLayout {
                        id: lifeColumn
                        x: 10; y: 10
                        width: parent.width - 20
                        spacing: 6

                        Text {
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            text: "État : " + (tab.statusLabels[tab.status] || tab.status) + (tab.engine.scsynthPid ? " — scsynth PID " + tab.engine.scsynthPid : "")
                            color: tab.status === "running" ? Theme.ok : (tab.status === "failed" ? Theme.mute : (tab.status === "waitingTimox" ? Theme.warn : Theme.text))
                            font.pixelSize: Theme.fontNormal
                        }
                        Text {
                            visible: !!tab.engine.error
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            text: "Dernière erreur : " + (tab.engine.error || "")
                            color: Theme.mute
                            font.pixelSize: Theme.fontSmall
                        }
                        ErrorBanner { Layout.fillWidth: true; text: tab.errorText; onDismissed: tab.errorText = "" }
                        Flow {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 5
                            Toggle { id: startButton; objectName: "button-start"; label: "Démarrer"; enabled: tab.canStart; onToggled: tab.lifecycle("start") }
                            Toggle { id: stopButton; objectName: "button-stop"; label: "Arrêter"; enabled: tab.canStop; onToggled: tab.lifecycle("stop") }
                            Toggle { id: restartButton; objectName: "button-restart"; label: "Redémarrer"; enabled: tab.status === "running"; onToggled: tab.lifecycle("restart") }
                        }
                        Text {
                            id: clock
                            objectName: "text-clock"
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            text: tab.engine.audioClock
                                  ? "Horloge audio : " + tab.engine.audioClock.sampleRate + " Hz, bloc de " + tab.engine.audioClock.bufferFrames
                                    + " trames (réglées dans TimoxVasio)"
                                  : "Horloge audio : moteur arrêté (fréquence et bloc réglés dans TimoxVasio)"
                            color: Theme.text
                            font.pixelSize: Theme.fontSmall
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: runtimeColumn.implicitHeight + 20
                    color: Theme.panel; radius: Theme.radiusXl; border.color: Theme.line
                    Column {
                        id: runtimeColumn
                        x: 10; y: 10
                        width: parent.width - 20
                        spacing: 3
                        SectionButton {
                            id: runtimeHeader
                            title: qsTr("Mesures du moteur")
                            expanded: true
                            onClicked: expanded = !expanded
                        }
                        Repeater {
                            model: [["CPU moyen", "cpuAvg", "%"], ["CPU crête", "cpuPeak", "%"], ["Synths", "synths", ""], ["UGens", "ugens", ""],
                                    ["Groupes", "groups", ""], ["Fréquence demandée", "sampleRateRequested", "Hz"],
                                    ["Fréquence effective", "sampleRateActual", "Hz"], ["Taille de bloc", "blockSize", "échantillons"],
                                    ["Buffer matériel", "hardwareBufferFrames", "trames"], ["Latence", "latencyMs", "ms"], ["Dernier /fail", "lastFail", ""]]
                            delegate: Text {
                                required property var modelData
                                visible: runtimeHeader.expanded && text !== ""
                                width: runtimeColumn.width
                                wrapMode: Text.Wrap
                                text: tab.runtimeLine(modelData[0], tab.runtime ? tab.runtime[modelData[1]] : undefined, modelData[2])
                                color: Theme.text
                                font.pixelSize: Theme.fontSmall
                            }
                        }
                        Text { visible: runtimeHeader.expanded && (!tab.runtime || tab.runtime.cpuAvg === undefined); text: "Aucune mesure (moteur arrêté)"; color: Theme.dim; font.pixelSize: Theme.fontSmall }
                    }
                }

                BenchPanel {
                    Layout.fillWidth: true
                    resource: tab.benches
                    parameters: tab.store ? tab.store.parameters : ({})
                    enabled: tab.status === "running"
                }
                Item { Layout.fillHeight: true }
            }

            NodeTree {
                Layout.minimumWidth: 0
                Layout.preferredHeight: 240
                Layout.fillWidth: true
                Layout.fillHeight: true
                resource: tab.nodeTree
                enabled: tab.status === "running"
            }
        }
    }
}
