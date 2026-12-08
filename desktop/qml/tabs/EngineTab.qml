import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"
import "../controls/EngineStatus.js" as EngineStatus
import "../panels"
import SCMixer.Theme

// Onglet Moteur : cycle de vie, horloge audio (lue sur TimoxVasio, non réglable ici), indicateurs
// d'exécution, arbre des nœuds et bancs de mesure.
Item {
    id: tab
    property var nodeTree: null
    property var benches: null
    property var commands: null
    property var store: null
    property var notifications: null
    signal journalRequested(string message)
    signal graphRequested()
    readonly property string lastError: engine.error || notifications?.lastActionError || ""

    readonly property var engine: store ? store.engine : ({})
    readonly property string status: engine.status || ""
    readonly property var runtime: store ? store.runtime : ({})
    readonly property bool canStart: status === "stopped" || status === "failed"
    readonly property bool canStop: status === "running" || status === "waitingTimox"
    property alias startButton: startButton
    property alias stopButton: stopButton
    property alias restartButton: restartButton

    function lifecycle(action) {
        commands[action](tab, (ok, message) => { if (!ok) notifications?.reportError(message) });
    }
    function inputChannelsText(channels) {
        if (channels == null) return qsTr("Indisponible")
        const ranges = []
        for (let i = 0; i < channels.length; ++i) {
            const first = channels[i]
            while (i + 1 < channels.length && channels[i + 1] === channels[i] + 1) ++i
            ranges.push(channels[i] === first ? String(first) : first + "–" + channels[i])
        }
        return ranges.join(", ") || qsTr("Aucune")
    }
    function runtimeLine(label, value, unit) {
        if (value === undefined || value === null)
            return "";
        var text = typeof value === "number" && !Number.isInteger(value) ? value.toFixed(1) : value;
        return label + " : " + text + (unit ? " " + unit : "");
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
                    implicitHeight: statusBox.implicitHeight + 2 * Theme.graphSectionGap
                    color: tab.status === "waitingTimox" ? Theme.cautionBg : Theme.bgPanel
                    radius: Theme.radiusSmall
                    ColumnLayout {
                        id: statusBox
                        anchors.centerIn: parent
                        width: parent.width - 2 * Theme.graphFramePadding
                        spacing: Theme.graphControlGap
                        RowLayout {
                            Rectangle {
                                implicitWidth: Theme.graphPinSize; implicitHeight: width; radius: width / 2
                                color: tab.status === "running" ? Theme.ok : tab.status === "failed" ? Theme.mute : tab.status === "waitingTimox" ? Theme.warn : Theme.textSecondary
                            }
                            Label {
                                Layout.fillWidth: true
                                objectName: "diagnostic-status"
                                text: tab.status === "waitingTimox" ? qsTr("En attente de TimoxVasio") : EngineStatus.label(tab.status).replace(/^./, c => c.toUpperCase())
                                font.weight: Font.DemiBold; color: Theme.textPrimary; wrapMode: Text.Wrap
                            }
                        }
                        Label {
                            visible: !!tab.engine.scsynthPid
                            text: qsTr("scsynth PID %1").arg(tab.engine.scsynthPid)
                            color: Theme.textSecondary
                        }
                    }
                }
                Flow {
                    Layout.fillWidth: true
                    visible: !!tab.lastError
                    spacing: Theme.graphControlGap
                    Label { text: qsTr("Dernière erreur"); color: Theme.stateDangerText; font.weight: Font.DemiBold }
                    Label {
                        text: tab.lastError; color: Theme.textPrimary; textFormat: Text.PlainText
                        width: Math.min(implicitWidth, parent.width); wrapMode: Text.Wrap
                    }
                    ActionButton { label: qsTr("Voir dans le journal"); onClicked: tab.journalRequested(tab.lastError) }
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: Theme.graphControlGap
                    ActionButton { id: startButton; objectName: "button-start"; label: qsTr("Démarrer"); enabled: tab.canStart; onClicked: tab.lifecycle("start") }
                    ActionButton { id: stopButton; objectName: "button-stop"; label: qsTr("Arrêter"); enabled: tab.canStop; onClicked: tab.lifecycle("stop") }
                    ActionButton { id: restartButton; objectName: "button-restart"; label: qsTr("Redémarrer"); enabled: tab.status === "running"; onClicked: tab.lifecycle("restart") }
                }
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: audioFacts.implicitHeight + 2 * Theme.graphSectionGap
                    color: Theme.bgPanel
                    radius: Theme.radiusSmall
                    ColumnLayout {
                        id: audioFacts
                        anchors.centerIn: parent
                        width: parent.width - 2 * Theme.graphFramePadding
                        Label { text: qsTr("Audio"); font.capitalization: Font.AllUppercase; font.weight: Font.DemiBold; color: Theme.textSecondary }
                        Repeater {
                            model: [
                                [qsTr("Pilote"), tab.engine.timoxVasio?.physicalDriverId],
                                [qsTr("Fréquence"), tab.engine.audioClock?.sampleRate, "Hz"],
                                [qsTr("Bloc de calcul"), tab.runtime?.blockSize, qsTr("échantillons")],
                                [qsTr("Tampon matériel"), tab.engine.audioClock?.bufferFrames, qsTr("trames")],
                                [qsTr("Latence d’entrée"), tab.engine.inputLatencyMs, "ms", qsTr("Indisponible")],
                                [qsTr("Latence de sortie"), tab.engine.outputLatencyMs, "ms", qsTr("Indisponible")],
                                [qsTr("Entrées attendues"), tab.inputChannelsText(tab.engine.expectedInputChannels)]
                            ]
                            delegate: RowLayout {
                                required property int index
                                required property var modelData
                                Layout.fillWidth: true
                                Label { Layout.preferredWidth: audioFacts.width * 0.35; text: modelData[0]; color: Theme.textSecondary; wrapMode: Text.Wrap }
                                Label {
                                    objectName: "diagnostic-audio-" + index
                                    Layout.fillWidth: true; wrapMode: Text.Wrap; textFormat: Text.PlainText; font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal
                                    text: modelData[1] === undefined || modelData[1] === null || modelData[1] === "" ? (modelData[3] || "—")
                                        : String(modelData[1]) + (modelData[2] ? " " + modelData[2] : "")
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: runtimeColumn.implicitHeight + 20
                    color: Theme.bgPanel; radius: Theme.radiusSmall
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
                            model: [[qsTr("CPU moyen"), "cpuAvg", "%"], [qsTr("CPU crête"), "cpuPeak", "%"], [qsTr("Synths"), "synths", ""], [qsTr("UGens"), "ugens", ""],
                                    [qsTr("Groupes"), "groups", ""], [qsTr("Fréquence demandée"), "sampleRateRequested", "Hz"],
                                    [qsTr("Fréquence effective"), "sampleRateActual", "Hz"], [qsTr("Taille de bloc"), "blockSize", "échantillons"],
                                    [qsTr("Buffer matériel"), "hardwareBufferFrames", "trames"], [qsTr("Délai de planification sclang"), "latencyMs", "ms"], [qsTr("Dernier /fail"), "lastFail", ""]]
                            delegate: Text {
                                required property var modelData
                                visible: runtimeHeader.expanded && text !== ""
                                width: runtimeColumn.width
                                wrapMode: Text.Wrap
                                text: tab.runtimeLine(modelData[0], tab.runtime ? tab.runtime[modelData[1]] : undefined, modelData[2])
                                color: Theme.textPrimary
                                font.pixelSize: Theme.fontSmall
                            }
                        }
                        Text {
                            visible: runtimeHeader.expanded && (!tab.runtime || tab.runtime.cpuAvg === undefined)
                            text: tab.status === "running" ? qsTr("En attente des mesures du moteur") : qsTr("Disponibles quand le moteur tourne")
                            color: Theme.textSecondary; font.pixelSize: Theme.fontSmall
                        }
                    }
                }

                Item { Layout.fillHeight: true }
                RowLayout {
                    ActionButton { label: qsTr("Arbre des nœuds"); onClicked: tree.visible = !tree.visible }
                    ActionButton { label: qsTr("Graphe audio"); onClicked: tab.graphRequested() }
                }
                SectionButton {
                    id: benchHeader
                    visible: !!tab.benches
                    title: qsTr("Bancs de mesure")
                    onClicked: expanded = !expanded
                }
                BenchPanel {
                    visible: benchHeader.visible && benchHeader.expanded
                    Layout.fillWidth: true
                    resource: tab.benches
                    parameters: tab.store ? tab.store.parameters : ({})
                    enabled: tab.status === "running"
                }
            }

            NodeTree {
                id: tree
                visible: false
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
