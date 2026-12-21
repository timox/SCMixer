pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Theme
import "../controls"
import "../dsp"
import "../controls/Contract.js" as Contract
import "FixedConsole.js" as Plan

Rectangle {
    id: strip
    required property var controller
    required property var lane
    readonly property bool input: lane?.kind === "source"
    readonly property var steps: lane?.steps ?? []
    readonly property var eq: steps.find(input ? Plan.eq : s => s.stage === "eq" && !s.custom)
    readonly property var filter: steps.find(Plan.filter)
    readonly property var mix: steps.find(s => s.stage === "mix" && !s.custom)
    readonly property var gain: steps.find(s => s.stage === "input")
    readonly property var cue: lane?.destinations.find(d => d.laneId === controller.lanes.find(l => l.outputId === "cue")?.id)
    readonly property string point: lane ? Plan.point(lane) : ""
    readonly property var frame: controller.spectra[point]
    readonly property var levels: frame?.stereoRms
    readonly property var clips: controller.probeStats[point]?.clips ?? 0
    readonly property color tint: input ? Theme.accent : Theme.ok
    objectName: "fixed-" + (lane?.id ?? "")
    color: Theme.bgSurface
    radius: Theme.radiusCard
    border.color: Theme.borderStrong
    function edit(step, fields) {
        if (step && lane && controller.adjustable) controller.edit(controller.rowOf(lane.id),step,fields,false)
    }
    function setting(step,key,value) { edit(step,{settings:{[key]:value}}) }
    function field(stage,key) {
        return Contract.field(controller.parameters,input ? "source" : "output",stage,key) || ({})
    }
    function db(a) { return a > 0 ? (20*Math.log10(a)).toLocaleString(Qt.locale(),"f",1)+" dB" : "−∞ dB" }
    component Caption: Label {
        color: Theme.textSecondary
        font.pixelSize: Theme.fontCaption
        elide: Text.ElideRight
    }
    component Sheet: DspSheetButton {
        required property var step
        stage: step?.stage ?? ""
        descriptors: Object.assign({}, strip.controller.stepDescriptor(strip.lane,step), {variants:false})
        value: step?.settings ?? ({})
        appliedVariant: step?.variant ?? null
        context: ({width:2,targetLabel:strip.lane?.name})
        dspLibrary: strip.controller.dspLibrary
        dspTarget: ({scope:step?.custom ? "lane" : strip.lane?.kind,
                     targetId:step?.custom ? strip.lane?.id : strip.lane?.sourceId || strip.lane?.outputId})
        visible: !!step
        enabled: available
    }
    component Variable: Knob {
        required property string key
        objectName: "fixed-" + key
        required property var step
        readonly property var sheet: step === strip.eq ? eqSheet : filterSheet
        dspHighlighted: sheet.highlightedKeys.includes(key)
        HoverHandler { onHoveredChanged: parent.sheet.highlightControl(parent.key,hovered) }
        readonly property var spec: step?.variant?.controls?.find(c => c.name === key)
        arcColor: ["airDb","presenceDb"].includes(key) ? Theme.ok : ["bodyDb","bassDb"].includes(key) ? Theme.warn : Theme.accent
        from: spec?.min ?? 0
        to: spec?.max ?? 1
        confirmedValue: step?.variant?.values?.[key] ?? defaultValue
        defaultValue: spec?.default ?? 0
        enabled: strip.controller.adjustable && !!spec && !step?.bypass
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        Layout.preferredWidth: 76
        onMoved: v => strip.edit(step,{values:{[key]:v}})
    }
    Rectangle { width: parent.width; height: 3; color: strip.tint }
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Theme.space2
        spacing: Theme.space1
        Label {
            text: strip.lane?.name ?? ""
            Layout.fillWidth: true
            elide: Text.ElideRight
            font.bold: true
            color: Theme.textStrong
        }
        Caption {
            Layout.fillWidth: true
            color: strip.tint
            text: strip.input ? qsTr("Entrées %1").arg(strip.controller.sourceInputs(strip.lane) ?? "—")
                : qsTr("Sorties %1").arg(strip.controller.channelRange(strip.lane?.destinations[0]?.firstChannel ?? 1,2))
        }
        ProbeHistoryImage {
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(110,strip.height*0.11)
            sample: strip.frame ?? null
            Caption { anchors.centerIn: parent; visible: !strip.frame; text: strip.controller.spectrumUnplaced.includes(strip.point) ? qsTr("Sonde non placée") : qsTr("En attente…") }
        }
        RowLayout {
            Caption { Layout.fillWidth: true; text: strip.input ? qsTr("Avant gain") : qsTr("Après traitement") }
            Caption { text: strip.frame?.invalidSignal ? qsTr("Signal invalide") : "CLIP " + (strip.frame ? strip.clips : "—")
                      color: strip.frame?.invalidSignal || strip.clips ? Theme.mute : Theme.textSecondary }
        }
        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            Sheet { id: gainSheet; step: strip.gain }
            Sheet { id: eqSheet; step: strip.eq; objectName: "fixed-eq-sheet" }
            Sheet { id: filterSheet; step: strip.filter }
            Sheet { id: mixSheet; step: strip.mix }
        }
        GridLayout {
            id: inputGrid
            visible: strip.input
            columns: 2
            rowSpacing: Theme.space1
            columnSpacing: Theme.space1
            Knob {
                Layout.columnSpan: 2
                Layout.alignment: Qt.AlignHCenter
                label: qsTr("Gain")
                dspHighlighted: gainSheet.highlightedKeys.includes("gain")
                HoverHandler { onHoveredChanged: gainSheet.highlightControl("gain",hovered) }
                enabled: strip.controller.adjustable
                confirmedValue: strip.gain?.settings.gain ?? 1
                descriptor: strip.field("input","gain")
                from: descriptor.min ?? 0
                to: descriptor.max ?? 1
                defaultValue: descriptor.default ?? confirmedValue
                formatter: strip.db
                onMoved: v => strip.setting(strip.gain,"gain",v)
            }
            Variable { step: strip.eq; key:"airDb"; label:qsTr("Air"); unit:"dB" }
            Variable { step: strip.eq; key:"presenceDb"; label:qsTr("Présence"); unit:"dB" }
            Variable { step: strip.eq; key:"bodyDb"; label:qsTr("Corps"); unit:"dB" }
            Variable { step: strip.eq; key:"bassDb"; label:qsTr("Grave"); unit:"dB" }
            Toggle {
                Layout.columnSpan: 2
                Layout.fillWidth: true
                checked: !!strip.filter && !strip.filter.bypass
                label: checked ? qsTr("VCF · Actif") : qsTr("VCF · Contourné")
                enabled: strip.controller.editable
                onToggled: on => strip.edit(strip.filter,{bypass:!on})
            }
            Variable { step: strip.filter; key:"centerHz"; label:qsTr("Fréquence"); unit:"Hz"; scale:"log" }
            Variable { step: strip.filter; key:"filterQ"; label:qsTr("Résonance") }
        }
        ColumnLayout {
            visible: !strip.input
            Layout.fillWidth: true
            Layout.preferredHeight: inputGrid.implicitHeight
            Repeater {
                model: strip.input ? 0 : 3
                Knob {
                    required property int index
                    readonly property string key: ["low","mid","high"][index]
                    Layout.alignment: Qt.AlignHCenter
                    label: [qsTr("Grave"),qsTr("Médium"),qsTr("Aigu")][index]
                    enabled: strip.controller.adjustable
                    dspHighlighted: eqSheet.highlightedKeys.includes(key)
                    HoverHandler { onHoveredChanged: eqSheet.highlightControl(parent.key,hovered) }
                    descriptor: strip.field("eq",key)
                    stageValue: strip.eq?.settings ?? ({})
                    arcColor: [Theme.warn, Theme.ok, Theme.accent][index]
                    from: descriptor.min ?? 0
                    to: descriptor.max ?? 1
                    defaultValue: descriptor.default ?? confirmedValue
                    confirmedValue: stageValue[key] ?? 0.5
                    onMoved: v => strip.setting(strip.eq,key,v)
                }
            }
        }
        RowLayout {
            Layout.fillHeight: true
            Layout.fillWidth: true
            ColumnLayout {
                Layout.fillWidth: true
                ValueField {
                    id: readout
                    objectName: "fixed-volume"
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    enabled: fader.enabled
                    Accessible.name: fader.label
                    property bool invalid: false
                    color: invalid ? Theme.stateDangerText : Theme.textStrong
                    Binding on text {
                        when: !readout.activeFocus
                        value: fader.valueText
                        restoreMode: Binding.RestoreNone
                    }
                    onActiveFocusChanged: { invalid = false; if (activeFocus) { text = fader.exactText(); selectAll() } }
                    onAccepted: { invalid = !fader.submit(text); if (!invalid) focus = false }
                    Keys.onEscapePressed: focus = false
                    HoverHandler { onHoveredChanged: mixSheet.highlightControl("volume",hovered) }
                }
                Fader {
                    id: fader
                    HoverHandler { onHoveredChanged: mixSheet.highlightControl("volume",hovered) }
                    Rectangle {
                        anchors.fill: parent
                        color: "transparent"
                        border.color: Theme.dspHighlight
                        visible: mixSheet.highlightedKeys.includes("volume")
                    }
                    Layout.alignment: Qt.AlignHCenter
                    Layout.fillHeight: true
                    label: qsTr("Volume %1").arg(strip.lane?.name ?? "")
                    descriptor: strip.field("mix","volume")
                    display: descriptor.display ?? null
                    from: descriptor.min ?? 0
                    to: descriptor.max ?? 1
                    defaultValue: descriptor.default ?? confirmedValue
                    enabled: strip.controller.adjustable
                    confirmedValue: strip.mix?.settings.volume ?? 1
                    onMoved: v => strip.setting(strip.mix,"volume",v)
                }
            }
            Item {
                Layout.fillHeight: true
                Layout.preferredWidth: 24
                Repeater {
                    model: fader.levelAxis.ticks
                    Caption {
                        required property real modelData
                        y: fader.y + fader.trackTop + fader.levelAxis.coordinate(modelData,0,fader.trackHeight) - height/2
                        text: String(modelData)
                    }
                }
            }
            Repeater {
                model: 2
                ColumnLayout {
                    required property int index
                    readonly property real level: strip.levels?.[index] ?? -1
                    Caption { Layout.alignment: Qt.AlignHCenter; text: parent.index ? "D" : "G" }
                    Meter {
                        Layout.fillHeight: true
                        Layout.preferredWidth: 16
                        Layout.alignment: Qt.AlignHCenter
                        readonly property real readingDb: parent.level > 0 ? 20*Math.log10(parent.level) : -120
                        meterModel: ({levels:{source:{rmsDb:readingDb,peakDb:-120}}})
                        Accessible.name: qsTr("Niveau RMS en dBFS")
                    }
                    Caption { Layout.preferredWidth: 42; horizontalAlignment: Text.AlignHCenter
                        text: parent.level < 0 ? "—" : strip.db(parent.level).replace(" dB","") }
                }
            }
        }
        RowLayout {
            Toggle {
                Layout.fillWidth: true
                label: qsTr("Muet")
                checked: !!strip.lane?.mute
                onColor: Theme.mute
                enabled: strip.controller.editable && !!strip.lane?.canMute
                onToggled: on => strip.controller.monitor(strip.controller.rowOf(strip.lane.id),{mute:on},false)
            }
            Toggle {
                Layout.fillWidth: true
                visible: strip.input
                label: qsTr("Cue")
                checked: !!strip.cue && !strip.cue.mute
                enabled: strip.controller.editable && !!strip.cue
                onToggled: strip.controller.toggleSend(strip.lane.id,strip.cue.laneId)
            }
        }
    }
}
