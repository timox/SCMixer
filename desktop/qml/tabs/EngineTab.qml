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
    property alias clockText: clock.text

    function lifecycle(action) {
        commands[action](tab, (ok, message) => { if (!ok) notifications?.reportError(message) });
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
                    implicitHeight: lifeColumn.implicitHeight + 20
                    color: tab.status === "waitingTimox" ? Theme.cautionBg : Theme.panel; radius: Theme.radiusXl; border.color: Theme.line
                    ColumnLayout {
                        id: lifeColumn
                        x: 10; y: 10
                        width: parent.width - 20
                        spacing: 6

                        Text {
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            text: qsTr("État : %1").arg(EngineStatus.label(tab.status)) + (tab.engine.scsynthPid ? qsTr(" — scsynth PID %1").arg(tab.engine.scsynthPid) : "")
                            color: tab.status === "running" ? Theme.ok : (tab.status === "failed" ? Theme.mute : (tab.status === "waitingTimox" ? Theme.warn : Theme.text))
                            font.pixelSize: Theme.fontNormal
                        }
                        Text {
                            visible: !!tab.lastError
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            textFormat: Text.PlainText
                            text: qsTr("Dernière erreur : %1").arg(tab.lastError)
                            color: Theme.stateDangerText
                            font.pixelSize: Theme.fontSmall
                        }
                        ActionButton {
                            visible: !!tab.lastError
                            label: qsTr("Voir dans le journal")
                            onClicked: tab.journalRequested(tab.lastError)
                        }
                        Flow {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 5
                            ActionButton { id: startButton; objectName: "button-start"; label: qsTr("Démarrer"); enabled: tab.canStart; onClicked: tab.lifecycle("start") }
                            ActionButton { id: stopButton; objectName: "button-stop"; label: qsTr("Arrêter"); enabled: tab.canStop; onClicked: tab.lifecycle("stop") }
                            ActionButton { id: restartButton; objectName: "button-restart"; label: qsTr("Redémarrer"); enabled: tab.status === "running"; onClicked: tab.lifecycle("restart") }
                        }
                        Label {
                            text: qsTr("Audio")
                            color: Theme.textTitle
                            font.bold: true
                        }
                        Label {
                            Layout.fillWidth: true
                            visible: !!tab.engine.timoxVasio?.physicalDriverId
                            text: qsTr("Pilote physique · %1").arg(tab.engine.timoxVasio?.physicalDriverId || "")
                            elide: Text.ElideRight
                        }
                        Text {
                            id: clock
                            objectName: "text-clock"
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            text: tab.engine.audioClock
                                  ? qsTr("Horloge audio : %1 Hz, bloc de %2 trames (réglées dans TimoxVasio)").arg(tab.engine.audioClock.sampleRate).arg(tab.engine.audioClock.bufferFrames)
                                  : qsTr("Horloge audio : moteur arrêté (fréquence et bloc réglés dans TimoxVasio)")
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
                            model: [[qsTr("CPU moyen"), "cpuAvg", "%"], [qsTr("CPU crête"), "cpuPeak", "%"], [qsTr("Synths"), "synths", ""], [qsTr("UGens"), "ugens", ""],
                                    [qsTr("Groupes"), "groups", ""], [qsTr("Fréquence demandée"), "sampleRateRequested", "Hz"],
                                    [qsTr("Fréquence effective"), "sampleRateActual", "Hz"], [qsTr("Taille de bloc"), "blockSize", "échantillons"],
                                    [qsTr("Buffer matériel"), "hardwareBufferFrames", "trames"], [qsTr("Latence"), "latencyMs", "ms"], [qsTr("Dernier /fail"), "lastFail", ""]]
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
                        Text { visible: runtimeHeader.expanded && (!tab.runtime || tab.runtime.cpuAvg === undefined); text: qsTr("Disponibles quand le moteur tourne"); color: Theme.dim; font.pixelSize: Theme.fontSmall }
                    }
                }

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
                Item { Layout.fillHeight: true }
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
