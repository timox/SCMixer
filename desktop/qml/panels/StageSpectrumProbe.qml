import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Theme
import SCMixer.Style as Styled
import "../controls"
import "../graphs"

ColumnLayout {
    id: probe
    required property var node
    required property string revision
    required property var resource
    property bool acquiring: false
    property bool pending: false
    property int generation: 0
    property var history: []
    property string error: ""
    property int position: 0
    readonly property var frame: history[position] || null
    readonly property var inputs: channels(node.reads)
    readonly property var outputs: channels(node.writes)
    readonly property string identity: JSON.stringify([revision, node.id, node.nodeId, source.currentValue, destination.currentValue])
    spacing: Theme.graphControlGap

    function channels(ports) {
        const choices = []
        for (const port of ports || []) {
            for (let i = 0; i < port.width; ++i) {
                const bus = port.first + i
                if (choices.some(item => item.bus === bus)) continue
                const side = port.width === 2 ? (i ? qsTr("Droite") : qsTr("Gauche")) : qsTr("Canal %1").arg(i + 1)
                choices.push({bus, label: qsTr("%1 · bus %2").arg(side).arg(bus)})
            }
        }
        return choices
    }
    function stop() {
        acquiring = false
        ++generation
        next.stop()
    }
    function reset() { stop(); history = []; position = 0; error = "" }
    function sample() {
        if (pending || !acquiring || !resource || !visible) return
        pending = true
        const ticket = generation
        const request = {revision, id:node.id, nodeId:node.nodeId, input:source.currentValue, output:destination.currentValue}
        resource.measureSpectrum(request, probe, (data, message) => {
            pending = false
            if (ticket !== generation) { sample(); return }
            if (message || !data?.before?.length || data.before.length !== data.after?.length || !(data.binHz > 0)) {
                error = message || qsTr("Mesure spectrale indisponible.")
                stop()
                return
            }
            history = history.slice(-39).concat([data])
            position = history.length - 1
            next.start()
        })
    }
    onIdentityChanged: reset()
    onVisibleChanged: if (!visible) stop()
    onResourceChanged: if (!resource) stop()
    Timer { id: next; interval: 180; onTriggered: probe.sample() }
    component Caption: Label {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        color: Theme.textSecondary
        font.pixelSize: Theme.fontSmall
    }
    ActionButton {
        objectName: "probe-start"
        Layout.fillWidth: true
        enabled: !!probe.resource && probe.inputs.length > 0 && probe.outputs.length > 0
        label: probe.acquiring ? qsTr("Figer le spectre") : probe.history.length ? qsTr("Reprendre la sonde") : qsTr("Sonder avant / après")
        onClicked: {
            if (probe.acquiring) probe.stop()
            else { probe.error = ""; probe.acquiring = true; probe.sample() }
        }
    }
    ColumnLayout {
        Layout.fillWidth: true
        visible: probe.inputs.length > 1 || probe.outputs.length > 1 || probe.acquiring || !!probe.frame
        Caption { text: qsTr("Avant · canal lu") }
        Styled.ComboBox {
            id: source
            objectName: "probe-input"
            Layout.fillWidth: true
            model: probe.inputs
            textRole: "label"; valueRole: "bus"
            Accessible.name: qsTr("Canal mesuré avant l’étage")
        }
        Caption { text: qsTr("Après · canal écrit (somme comprise)") }
        Styled.ComboBox {
            id: destination
            objectName: "probe-output"
            Layout.fillWidth: true
            model: probe.outputs
            textRole: "label"; valueRole: "bus"
            Accessible.name: qsTr("Canal mesuré après l’étage")
        }
    }
    Caption {
        visible: !!probe.error || (probe.acquiring && !probe.frame)
        text: probe.error || qsTr("Acquisition du spectre…")
        color: probe.error ? Theme.stateDangerText : Theme.textSecondary
    }
    Caption {
        visible: !!probe.frame
        readonly property var rise: probe.frame?.rise
        text: !rise ? qsTr("Aucune hausse spectrale localisée sur ce relevé.")
            : qsTr("%1 Hz · %2 · %3 dBFS après")
                .arg(Number(rise.hz).toLocaleString(Qt.locale(), "f", 0))
                .arg(rise.deltaDb === null ? qsTr("sous le plancher avant") : qsTr("+%1 dB").arg(Number(rise.deltaDb).toLocaleString(Qt.locale(), "f", 1)))
                .arg(Number(rise.afterDb).toLocaleString(Qt.locale(), "f", 1))
    }
    Caption { visible: !!probe.frame; text: qsTr("Avant en pointillé · après en trait plein") }
    SpectrumGraph {
        id: comparison
        Layout.fillWidth: true
        Layout.preferredHeight: Theme.graphNodeHeight * 4
        visible: !!probe.frame
        readonly property int first: Math.max(0, Math.ceil(20 / (probe.frame?.binHz || 1)) - 1)
        readonly property int end: Math.min(probe.frame?.after.length || 0, Math.floor(20000 / (probe.frame?.binHz || 1)))
        bandsHz: probe.frame ? Array.from({length:Math.max(0,end-first)}, (_,i)=>(i+first+1)*probe.frame.binHz) : []
        series: probe.frame ? [{color:Theme.signalPre, dashed:true, values:probe.frame.before.slice(first,end)},
                               {color:Theme.signalPost, values:probe.frame.after.slice(first,end)}] : []
        markerHz: probe.frame?.rise?.hz || 0
        markerLabel: markerHz ? qsTr("%1 Hz").arg(Math.round(markerHz)) : ""
        topDb: Math.max(0, Math.ceil((probe.frame ? Math.max(...probe.frame.before,...probe.frame.after) : 0)/6)*6)
    }
    Caption {
        visible: !!probe.frame
        text: qsTr("Historique après · %1 · %2 / %3")
            .arg(probe.frame ? Qt.formatTime(new Date(probe.frame.capturedAt), "HH:mm:ss.zzz") : "")
            .arg(probe.position + 1).arg(probe.history.length)
    }
    Canvas {
        id: waterfall
        Layout.fillWidth: true
        Layout.preferredHeight: Theme.graphNodeHeight * 2
        visible: !!probe.frame
        readonly property var frames: probe.history
        readonly property int selected: probe.position
        onFramesChanged: requestPaint()
        onSelectedChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            ctx.fillStyle = Theme.bgCanvas
            ctx.fillRect(0,0,width,height)
            const left = comparison.xOf(20)
            const span = comparison.xOf(20000) - left
            const row = height / Math.max(1,frames.length)
            ctx.fillStyle = Theme.signalPost
            for (let j = 0; j < frames.length; ++j) {
                const f = frames[j]
                for (let x = 0; x < span; ++x) {
                    const lo = Math.max(0,Math.ceil(20 * Math.pow(1000,x/span)/f.binHz)-1)
                    const hi = Math.min(f.after.length,Math.max(lo+1,Math.ceil(20*Math.pow(1000,(x+1)/span)/f.binHz)-1))
                    if (hi <= lo) continue
                    let level = f.after[lo]
                    for (let k=lo+1; k<hi; ++k) level = Math.max(level,f.after[k])
                    ctx.globalAlpha = Math.max(0,Math.min(1,(level+96)/96))
                    ctx.fillRect(left+x,j*row,1,Math.ceil(row))
                }
            }
            ctx.globalAlpha = 1
            ctx.strokeStyle = Theme.selection
            ctx.strokeRect(0,selected*row,width,row)
        }
    }
    Styled.Slider {
        objectName: "probe-history"
        Layout.fillWidth: true
        visible: probe.history.length > 1
        enabled: !probe.acquiring
        to: Math.max(1,probe.history.length-1)
        value: probe.position
        Accessible.name: qsTr("Relevé de l’historique spectral")
        onMoved: probe.position = Math.round(value)
    }
}
