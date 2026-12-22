import QtQuick
import SCMixer.Style as Styled
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"
import "../controls/EngineStatus.js" as EngineStatus
import "../panels"
import SCMixer.Theme

// Onglet Moteur : cycle de vie, choix du pilote audio, indicateurs et bancs de mesure.
Item {
    id: tab
    property var benches: null
    property var commands: null
    property var store: null
    property var notifications: null
    signal journalRequested(string message)
    signal lanesRequested()
    readonly property string lastError: engine.error || notifications?.lastActionError || ""

    readonly property var engine: store ? store.engine : ({})
    readonly property string status: engine.status || ""
    readonly property var runtime: store ? store.runtime : ({})
    readonly property bool canStart: status === "stopped" || status === "failed"
    readonly property bool canStop: status === "running" || status === "waitingTimox"
    property alias startButton: startButton
    property alias stopButton: stopButton
    property alias restartButton: restartButton

    property bool readingDriver: false
    property var drivers: []
    property var caps: null
    property var wasapi: null
    readonly property var wasapiOutputs: (wasapi?.outputs || []).filter(device => device.interface && device.channels >= 2)
    readonly property var selectedOutput: wasapiOutputs[wasapiOutput.currentIndex]
    readonly property var wasapiInputs: selectedOutput
        ? (wasapi?.inputs || []).filter(device => device.interface === selectedOutput.interface) : []
    function configureWasapi(save) {
        readingDriver = true
        drivers = []
        audioError = ""
        const fields = save ? {
            backend: "wasapi", mode: wasapiMode.currentIndex === 0 ? "shared" : "exclusive",
            input: wasapiInputs[wasapiInput.currentIndex].id, output: selectedOutput.id,
            only: selectedOutput.channels >= 4 ? null : wasapiOnly.currentIndex === 0 ? "master" : "cue"
        } : {}
        commands.audio(save ? "select" : "wasapi-list", fields, tab, (ok, message, json) => {
            readingDriver = false
            if (!ok) {
                audioError = message
                notifications?.reportError(message)
                return
            }
            wasapi = save ? null : JSON.parse(json)
            if (!save) {
                wasapiOutput.currentIndex = wasapiOutputs.findIndex(device => device.id === audio.output)
                wasapiInput.currentIndex = wasapiInputs.findIndex(device => device.id === audio.input)
                wasapiMode.currentIndex = audio.mode === "shared" ? 0 : audio.mode === "exclusive" ? 1 : -1
                wasapiOnly.currentIndex = audio.only ? (audio.only === "master" ? 0 : 1) : -1
                if (!wasapiOutputs.length)
                    audioError = qsTr("Aucune sortie WASAPI stéréo avec une interface identifiable.")
            }
        })
    }
    property string audioError: ""
    readonly property var audio: engine.audioSelection || ({})
    function configure(action) {
        wasapi = null
        const name = action === "timox" ? null : driver.currentText
        const only = caps && caps.outputs < 4 ? (single.currentIndex === 0 ? "master" : "cue") : null
        const request = action === "timox" ? "select" : action
        const fields = request === "list" ? {} : request === "select" ? { driver: name, only: name ? only : null } : { driver: name }
        readingDriver = true
        audioError = ""
        if (action !== "select") caps = null
        commands.audio(request, fields, tab, (ok,message,json) => {
            readingDriver = false
            if (!ok) {
                audioError = message
                notifications?.reportError(message)
                return
            }
            const result = JSON.parse(json)
            if (action === "list") {
                drivers = result.drivers
                driver.currentIndex = drivers.indexOf(audio.driver)
                if (!drivers.length) audioError = qsTr("Aucun pilote ASIO direct détecté.")
            } else if (request === "select") {
                drivers = []
            } else {
                caps = result
                single.currentIndex = name === audio.driver && audio.only ? (audio.only === "master" ? 0 : 1) : -1
            }
        })
    }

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
        var text = typeof value === "number" && !Number.isInteger(value) ? Theme.decimal(value, 1) : value;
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
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: tab.engine.audioSelection !== undefined
                    Text {
                        objectName: "selected-audio-backend"
                        Layout.fillWidth: true
                        color: Theme.textPrimary
                        wrapMode: Text.Wrap
                        text: qsTr("Mode audio choisi · %1").arg(EngineStatus.audioMode(tab.engine))
                              + (tab.audio.only ? " · " + (tab.audio.only === "master" ? qsTr("Master seul") : qsTr("Cue seul")) + " → 1–2" : "")
                    }
                    Flow {
                        Layout.fillWidth: true
                        spacing: Theme.graphControlGap
                        ActionButton {
                            objectName: "choose-timox"
                            label: qsTr("Utiliser TimoxVasio")
                            enabled: tab.canStart && !tab.readingDriver
                            onClicked: tab.configure("timox")
                        }
                        ActionButton {
                            objectName: "choose-asio"
                            label: qsTr("Choisir ASIO direct…")
                            enabled: tab.canStart && !tab.readingDriver
                            onClicked: tab.configure("list")
                        }
                        ActionButton {
                            objectName: "choose-wasapi"
                            label: qsTr("Choisir WASAPI direct…")
                            enabled: tab.canStart && !tab.readingDriver
                            onClicked: tab.configureWasapi(false)
                        }
                    }
                    ColumnLayout {
                        visible: !!tab.wasapi && tab.canStart
                        enabled: !tab.readingDriver
                        Layout.fillWidth: true
                        Label {
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            text: qsTr("Choisissez les deux périphériques de la même interface.")
                        }
                        Styled.ComboBox {
                            id: wasapiOutput
                            objectName: "wasapi-output"
                            Layout.fillWidth: true
                            Accessible.name: qsTr("Sortie WASAPI")
                            model: tab.wasapiOutputs
                            textRole: "name"
                            displayText: currentIndex < 0 ? qsTr("Choisir la sortie WASAPI") : currentText
                            onActivated: { wasapiInput.currentIndex = -1; wasapiOnly.currentIndex = -1 }
                        }
                        Styled.ComboBox {
                            id: wasapiInput
                            objectName: "wasapi-input"
                            Layout.fillWidth: true
                            Accessible.name: qsTr("Entrée WASAPI")
                            model: tab.wasapiInputs
                            textRole: "name"
                            displayText: currentIndex < 0 ? qsTr("Choisir l’entrée de la même interface") : currentText
                        }
                        Styled.ComboBox {
                            id: wasapiMode
                            objectName: "wasapi-mode"
                            Layout.fillWidth: true
                            Accessible.name: qsTr("Mode WASAPI")
                            model: [qsTr("Partagé"), qsTr("Exclusif")]
                            displayText: currentIndex < 0 ? qsTr("Choisir le mode WASAPI") : currentText
                        }
                        Styled.ComboBox {
                            id: wasapiOnly
                            objectName: "wasapi-only"
                            Layout.fillWidth: true
                            visible: !!tab.selectedOutput && tab.selectedOutput.channels < 4
                            Accessible.name: qsTr("Écoute sur les sorties WASAPI 1–2")
                            model: [qsTr("Master seul → 1–2"), qsTr("Cue seul → 1–2")]
                            displayText: currentIndex < 0 ? qsTr("Choisir l’écoute sur 1–2") : currentText
                        }
                        Flow {
                            Layout.fillWidth: true
                            spacing: Theme.graphControlGap
                            ActionButton {
                                objectName: "save-wasapi"
                                label: qsTr("Enregistrer WASAPI")
                                enabled: !!tab.selectedOutput && wasapiInput.currentIndex >= 0 && wasapiMode.currentIndex >= 0
                                         && (tab.selectedOutput.channels >= 4 || wasapiOnly.currentIndex >= 0)
                                onClicked: tab.configureWasapi(true)
                            }
                            ActionButton { label: qsTr("Annuler"); onClicked: { tab.wasapi = null; tab.audioError = "" } }
                        }
                    }
                    ActionButton {
                        visible: !!tab.audio.probing
                        label: qsTr("Arrêter la sonde ou fermer le panneau du pilote")
                        onClicked: tab.lifecycle("cancelProbe")
                    }
                    ColumnLayout {
                        visible: tab.drivers.length > 0 && tab.canStart
                        enabled: !tab.readingDriver
                        Layout.fillWidth: true
                        Styled.ComboBox {
                            id: driver
                            objectName: "audio-driver"
                            Layout.fillWidth: true
                            model: tab.drivers
                            Accessible.name: qsTr("Pilote ASIO")
                            onActivated: {
                                tab.caps = null
                                tab.audioError = ""
                                if (currentIndex >= 0) tab.configure("inspect")
                            }
                        }
                        Text {
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            color: Theme.textSecondary
                            text: tab.caps ? qsTr("%1 entrées · %2 sorties · %3 Hz · tampon préféré %4").arg(tab.caps.inputs).arg(tab.caps.outputs).arg(tab.caps.sampleRate).arg(tab.caps.bufferFrames)
                                  : qsTr("Choisissez le pilote ASIO de l’interface.")
                        }
                        Styled.ComboBox {
                            id: single
                            objectName: "audio-only"
                            visible: !!tab.caps && tab.caps.outputs < 4
                            Layout.fillWidth: true
                            Accessible.name: qsTr("Écoute sur les sorties 1–2")
                            model: [qsTr("Master seul → 1–2"), qsTr("Cue seul → 1–2")]
                            displayText: currentIndex < 0 ? qsTr("Choisir l’écoute sur 1–2") : currentText
                        }
                        Flow {
                            Layout.fillWidth: true
                            spacing: Theme.graphControlGap
                            ActionButton { visible: driver.currentIndex >= 0; label: qsTr("Lire les capacités"); onClicked: tab.configure("inspect") }
                            ActionButton { visible: driver.currentIndex >= 0; label: qsTr("Panneau ASIO…"); onClicked: tab.configure("panel") }
                            ActionButton {
                                objectName: "audio-save"
                                label: qsTr("Enregistrer ASIO")
                                enabled: driver.currentIndex >= 0 && !!tab.caps && (tab.caps.outputs >= 4 || single.currentIndex >= 0)
                                onClicked: tab.configure("select")
                            }
                            ActionButton { label: qsTr("Annuler"); onClicked: { tab.drivers = []; tab.audioError = "" } }
                        }
                    }
                    Text {
                        visible: !tab.canStart || !!tab.audioError
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        color: tab.audioError ? Theme.mute : Theme.textSecondary
                        text: tab.audioError || qsTr("Arrêtez le moteur pour changer de pilote.")
                    }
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
                                [qsTr("Pilote"), tab.engine.audioBackend === "pipewire" ? "PipeWire (JACK)" : tab.audio.outputName || tab.audio.driver || tab.engine.timoxVasio?.physicalDriverId],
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
                    ActionButton { label: qsTr("Couloirs"); onClicked: tab.lanesRequested() }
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

        }
    }
}
