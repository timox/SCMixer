pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Theme
import SCMixer.Actions
import "../controls"
import "../controls/Contract.js" as Contract
import "../graphs"
import "../panels"

Flickable {
    id: masterView
    required property var store
    required property var target
    required property var analyzer
    required property var heldPeaks
    property string selectedStage: ""
    required property var recorder
    required property bool connected
    signal stagePicked(string stage)
    readonly property var settings: store?.master || ({})
    readonly property bool narrow: width < 900
    readonly property bool activeRecording: ["recording", "paused"].includes(recorder?.state?.state)
    function summary(stage) {
        const value = settings[stage.stage] || {}
        if (stage.variantName) return stage.variantName
        if (Number.isFinite(value.hz)) return Theme.formatValue(value.hz, "Hz", 1)
        if (Number.isFinite(value.volume)) return (value.volume > 0 ? Theme.decimal(20*Math.log10(value.volume), 1) : "−∞") + " dB"
        if (Number.isFinite(value.ceilingDb)) return qsTr("Plafond %1 dB").arg(value.ceilingDb)
        if (Number.isFinite(value.thresholdDb)) return qsTr("Seuil %1 dB").arg(value.thresholdDb)
        const extraBands = store?.parameters?.output?.[stage.stage]?.extraBands
        if (extraBands) return qsTr("%1 bandes").arg(["low","mid","high"].filter(k => Number.isFinite(value[k])).length
                                                     + extraBands.filter(k => value[k+"Enabled"]).length)
        if (Number.isFinite(value.lo) && Number.isFinite(value.hi)) return qsTr("%1 à %2").arg(value.lo).arg(value.hi)
        return stage.loadedModel || ""
    }
    contentWidth: width
    contentHeight: layout.implicitHeight
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    ScrollBar.vertical: ScrollBar {}
    onTargetChanged: Qt.callLater(() => target?.refresh())
    Connections {
        target: masterView.store
        function onOutputsChanged() { masterView.target?.refresh() }
    }

    component Card: GroupBox {
        padding: Theme.space5
        topPadding: titleLabel.implicitHeight + 2 * padding
        label: Label {
            id: titleLabel
            x: parent.padding; y: parent.padding
            text: parent.title
            color: Theme.textStrong
            font.pixelSize: Theme.fontTitle
            font.weight: Font.DemiBold
        }
        background: Rectangle { radius: Theme.radiusCard; color: Theme.bgSurface; border.color: Theme.borderStrong }
    }
    GridLayout {
        id: layout
        width: masterView.width
        columns: masterView.narrow ? 1 : 2
        ColumnLayout {
            Layout.row: masterView.narrow ? 1 : 0
            Layout.column: 0
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Card {
                title: qsTr("Chaîne Master")
                Layout.fillWidth: true
                contentItem: ChainStrip {
                    chain: masterView.target?.graph || []
                    processingTarget: masterView.target
                    selectedStage: masterView.selectedStage
                    settings: masterView.settings
                    summaryFor: stage => masterView.summary(stage)
                    hasCurve: stage => !!masterView.store?.parameters?.output?.[stage]?.ui?.graph
                    onPicked: stage => masterView.stagePicked(stage)
                }
            }
            Card {
                title: qsTr("Analyseur Master")
                Layout.fillWidth: true
                Layout.preferredHeight: 262
                contentItem: ColumnLayout {
                    SpectrumGraph {
                        Layout.fillWidth: true; Layout.fillHeight: true
                        bandsHz: masterView.analyzer?.state?.bandsHz || []
                        bottomDb: -90
                        ticksHz: [20,50,100,200,500,1000,2000,5000,10000,20000]
                        ticksDb: [0,-18,-36,-54,-72,-90]
                        readonly property var levels: masterView.analyzer?.spectrum?.mid || []
                        readonly property bool running: masterView.analyzer?.state?.state === "running"
                        emptyText: !running ? qsTr("Analyse arrêtée") : !levels.length ? qsTr("En attente des mesures…") : ""
                        series: running ? [{values: masterView.heldPeaks, color: Theme.signalPre, dashed:true, width:1.5},
                                           {values: levels, color: Theme.signalPost}] : []
                    }
                    Label { text: masterView.heldPeaks.length ? qsTr("Spectre (plein) · crête maintenue (pointillé)") : qsTr("Spectre"); color: Theme.textSecondary }
                    ActionButton {
                        text: masterView.analyzer?.state?.state === "running" ? qsTr("Arrêter l’analyse") : qsTr("Démarrer l’analyse")
                        enabled: masterView.connected && masterView.store?.engine?.status === "running" && !!masterView.analyzer && !masterView.analyzer.pending
                        onClicked: masterView.analyzer.state.state === "running" ? masterView.analyzer.stop() : masterView.analyzer.start()
                    }
                }
            }
            GridLayout {
                Layout.fillWidth: true
                columns: masterView.narrow ? 1 : 2
                Repeater {
                    model: ["limiter","compressor"]
                    Card {
                        id: curve
                        required property string modelData
                        readonly property bool limiting: modelData === "limiter"
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        Layout.preferredHeight: 176
                        title: limiting ? qsTr("Limiteur (plein) · écrêteur (pointillé)") : qsTr("Transfert du compresseur")
                        StageResponse {
                            id: response
                            stage: curve.modelData; count: 97; target: masterView.target
                            settings: masterView.settings[stage]
                            active: !masterView.settings.variants?.[stage]
                        }
                        StageResponse {
                            id: clipper
                            stage: "clipper"; count: 97; target: masterView.target
                            settings: masterView.settings.clipper
                            active: curve.limiting && !masterView.settings.variants?.clipper
                        }
                        contentItem: TransferGraph {
                            objectName: "master-" + curve.modelData + "-transfer"
                            readonly property var dbPoints: clipper.rows.filter(p => p.in > 0 && p.out > 0)
                                .map(p => ({inDb:20*Math.log10(p.in), outDb:20*Math.log10(p.out)}))
                            series: [{points:response.rows,xKey:"inDb",yKey:"outDb",color:Theme.dynamics},
                                     {points:dbPoints,xKey:"inDb",yKey:"outDb",color:Theme.textPrimary,dashed:true}]
                            highIn: Math.max(0,...response.rows.map(p => p.inDb),...dbPoints.map(p => p.inDb))
                            highOut: highIn
                            emptyText: !response.rows.length && !dbPoints.length ? qsTr("Courbe indisponible") : ""
                            thresholds: !curve.limiting && response.rows.length && Number.isFinite(masterView.settings.compressor?.thresholdDb)
                                ? [{value:masterView.settings.compressor.thresholdDb,label:qsTr("Seuil %1 dB").arg(masterView.settings.compressor.thresholdDb)}] : []
                        }
                    }
                }
            }
        }
        GridLayout {
            Layout.column: masterView.narrow ? 0 : 1
            Layout.row: 0
            Layout.alignment: Qt.AlignTop
            Layout.preferredWidth: 330
            Layout.fillWidth: masterView.narrow
            columns: 1
            Card {
                Layout.row: masterView.narrow ? 0 : 1
                Layout.column: 0
                title: qsTr("Prise")
                Layout.fillWidth: true
                background: Rectangle {
                    radius: Theme.radiusCard
                    color: masterView.activeRecording ? Theme.dangerBg : Theme.bgSurface
                    border.color: masterView.activeRecording ? Theme.mute : Theme.borderStrong
                }
                contentItem: ColumnLayout {
                    RecordStatus {
                        id: recordingStatus
                        recording: masterView.recorder?.state || ({})
                        connected: masterView.connected
                        detailed: true
                        buttonName: "master-stop-recording"
                    }
                    Label {
                        visible: masterView.activeRecording
                        text: recordingStatus.duration(recordingStatus.recording.recordedSeconds)
                        font.family: Theme.fontMono; font.weight: Font.Medium
                        font.pixelSize: Theme.fontMonoNormal
                        color: Theme.textStrong
                    }
                    ActionButton {
                        visible: masterView.activeRecording
                        enabled: masterView.connected
                        text: masterView.recorder?.state?.state === "paused" ? qsTr("Reprendre") : qsTr("Pause")
                        onClicked: masterView.recorder.state.state === "paused" ? masterView.recorder.resume() : GlobalActions.pauseRecording()
                    }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.WrapAnywhere
                        text: masterView.activeRecording ? ["Master", "WAV",
                              masterView.recorder.state.sampleRate ? masterView.recorder.state.sampleRate/1000 + " kHz" : "",
                              recordingStatus.formatLabel].filter(Boolean).join(" · ") : qsTr("Enregistrement arrêté")
                        color: Theme.textSecondary
                    }
                    Label {
                        visible: masterView.activeRecording && text.length > 0
                        Layout.fillWidth: true
                        wrapMode: Text.WrapAnywhere
                        text: masterView.recorder?.state?.file || ""
                        color: Theme.textSecondary
                    }
                }
            }
            Card {
                Layout.row: masterView.narrow ? 1 : 0
                Layout.column: 0
                title: qsTr("Sorties")
                Layout.fillWidth: true
                contentItem: RowLayout {
                    Repeater {
                        model: ["master","cue"]
                        ColumnLayout {
                            id: output
                            required property string modelData
                            readonly property var meter: masterView.connected && masterView.store?.engine?.status === "running" ? masterView.store.meterModel(modelData) : null
                            Layout.fillWidth: true
                            Label {
                                text: [output.modelData === "master" ? "Master" : "Cue",
                                       Contract.outputChannelsLabel(masterView.store?.outputChannels,output.modelData)].filter(Boolean).join(" · ")
                                color: Theme.textSecondary
                            }
                            RowLayout {
                                Meter { meterModel: output.meter; channel: "left" }
                                Meter { meterModel: output.meter; channel: "right" }
                                GridLayout {
                                    columns: 2
                                    Repeater {
                                        model: ["peakDb","rmsDb"]
                                        delegate: RowLayout {
                                            id: reading
                                            required property string modelData
                                            Layout.columnSpan: 2
                                            Repeater {
                                                model: ["left","right"]
                                                delegate: Column {
                                                    required property string modelData
                                                    readonly property var db: output.meter?.levels[modelData]?.[reading.modelData]
                                                    Label {
                                                        text: (reading.modelData === "peakDb" ? qsTr("Crête") : "RMS") + (parent.modelData === "left" ? " G" : " D")
                                                        font.pixelSize: Theme.fontCaption; color: Theme.textSecondary
                                                    }
                                                    Label {
                                                        text: Number.isFinite(parent.db) ? parent.db.toLocaleString(Qt.locale(),"f",1) : "—"
                                                        font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal
                                                        color: reading.modelData === "peakDb" && parent.db > -3 ? Theme.warn : Theme.textPrimary
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
