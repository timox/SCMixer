pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Theme
import "../controls"

// Les repères utilisent les millisecondes du moteur, indépendamment de la cadence de l'interface.
ColumnLayout {
    id: grid
    objectName: "beat-grid"
    required property var controller
    readonly property var frame: controller.beatFrame
    property var attacks: []
    property int endMs: 0
    property int a: -1
    property int b: -1
    property int beats: 1
    property bool frozen: false
    property int cursor: -1
    property real estimate: 0
    property int origin: -1
    property var wave: []
    property int zoom: 1
    property int offset: 0
    property real factor: 1
    property var taps: []
    property real tapped: 0
    property bool keepPhase: false
    property real pinnedBpm: 0
    readonly property int span: 8000 / zoom
    readonly property real baseBpm: b > a ? 60000*beats/(b-a) : estimate
    readonly property real bpm: pinnedBpm || (tapped || baseBpm)*factor
    readonly property real period: bpm > 0 ? 60000/bpm : 0
    readonly property int first: keepPhase ? (frame?.anchor ?? -1) : a < 0 ? origin : a+offset
    readonly property int focusTime: cursor >= 0 ? attacks[cursor] : endMs
    readonly property int startMs: Math.max(endMs-8000,Math.min(endMs-span, focusTime-span/2))
    function tap(now) {
        const gap = now-taps[taps.length-1]
        if (gap < 100) return
        taps = gap > 3000 ? [now] : taps.slice(-7).concat([now])
        tapped = taps.length > 1 ? 60000*(taps.length-1)/(now-taps[0]) : 0
        factor = 1
    }
    function live() {
        wave = []
        offset = 0
        factor = 1
        taps = []
        tapped = 0
        keepPhase = false
        pinnedBpm = 0
        zoom = 1
        frozen = false
        cursor = -1
        a = -1
        b = -1
        attacks = []
        estimate = 0
        origin = -1
        graph.requestPaint()
    }
    function choose(mark) {
        if (!attacks.includes(mark)) return
        frozen = true
        cursor = attacks.indexOf(mark)
        if (b >= 0 || a < 0 || mark <= a) {
            offset = 0
            a = mark
            b = -1
        } else {
            b = mark
            beats = Math.max(1,Math.min(Math.floor((b-a)/100),Math.round((b-a)*(pinnedBpm || tapped || estimate)/60000)))
        }
        graph.requestPaint()
    }
    onFrameChanged: {
        if (!frame) { live(); return }
        if (frozen || frame.time === undefined || frame.mode === "follow") return
        endMs = frame.time
        estimate = frame.bpm
        origin = frame.anchor ?? -1
        const recent = attacks.filter(t => t >= endMs-8000)
        for (const t of Array.from(frame.attacks ?? [frame.mark]))
            if (t >= 0 && t >= endMs-8000 && !recent.includes(t)) recent.push(t)
        if (frame.wave) {
            const values = wave.concat(Array.from(frame.wave))
            let index = 0
            while (index < values.length && values[index] < endMs-8000) index += 2
            wave = values.slice(index)
        }
        attacks = recent
        if (visible) graph.requestPaint()
    }
    onVisibleChanged: graph.requestPaint()
    onPeriodChanged: graph.requestPaint()
    onFirstChanged: graph.requestPaint()
    onStartMsChanged: graph.requestPaint()
    onZoomChanged: graph.requestPaint()
    Label {
        Layout.fillWidth: true
        text: grid.a < 0 ? qsTr("Cliquez sur une attaque pour fixer A et figer les 8 dernières secondes.")
              : grid.b < 0 ? qsTr("Cliquez sur une attaque suivante pour placer B.") : qsTr("Vérifiez les temps entre A et B. Un clic replace A.")
        color: Theme.textSecondary
        wrapMode: Text.Wrap
    }
    Canvas {
        id: graph
        Layout.fillWidth: true
        implicitHeight: Theme.toolbarHeight * 3
        activeFocusOnTab: true
        Accessible.name: qsTr("Grille de tempo · flèches pour parcourir les attaques, Entrée pour poser un repère")
        Accessible.description: cursorText.text
        function move(step) {
            if (!grid.attacks.length) return
            grid.frozen = true
            grid.cursor = Math.max(0, Math.min(grid.attacks.length-1,grid.cursor < 0 ? (step < 0 ? grid.attacks.length-1 : 0) : grid.cursor + step))
            requestPaint()
        }
        Keys.onLeftPressed: move(-1)
        Keys.onRightPressed: move(1)
        Keys.onReturnPressed: grid.choose(grid.attacks[grid.cursor])
        Keys.onEnterPressed: grid.choose(grid.attacks[grid.cursor])
        Keys.onEscapePressed: grid.live()
        onActiveFocusChanged: requestPaint()
        onPaint: {
            const c = getContext("2d")
            c.fillStyle = Theme.bgRaised
            c.fillRect(0,0,width,height)
            const x = t => Math.round((t-grid.startMs)*width/grid.span)
            c.fillStyle = Theme.textSecondary
            c.globalAlpha = 0.45
            for (let i=0;i<grid.wave.length-1;i+=2) {
                const h = Math.min(1,grid.wave[i+1])*height
                c.fillRect(x(grid.wave[i]),(height-h)/2,Math.max(1,width*20/grid.span),h)
            }
            c.globalAlpha = 1
            const first = grid.first
            if (grid.period >= 100 && first >= 0) {
                c.fillStyle = Theme.focusRing
                const left = first + Math.ceil((grid.startMs-first)/grid.period)*grid.period
                for (let t = left; t <= grid.startMs+grid.span; t += grid.period) {
                    const downbeat = grid.frame?.cue && Math.round((t-first)/grid.period) % grid.frame.cue.meter === 0
                    c.fillRect(x(t),0,downbeat ? 3 : 1,height*0.52)
                }
            }
            c.fillStyle = Theme.textSecondary
            for (const mark of grid.attacks) c.fillRect(x(mark)-1,height*0.55,2,height*0.45)
            if (activeFocus) {
                c.strokeStyle = Theme.focusRing
                c.strokeRect(1,1,width-2,height-2)
                if (grid.cursor >= 0) {
                    c.fillStyle = Theme.textStrong
                    c.fillRect(x(grid.attacks[grid.cursor])-3,height-6,6,6)
                }
            }
            c.fillStyle = Theme.warn
            for (const mark of [grid.a,grid.b]) {
                if (mark < 0 || mark < grid.startMs || mark > grid.startMs+grid.span) continue
                c.fillRect(x(mark)-1,0,3,height)
                c.fillText(mark === grid.a ? "A" : "B",Math.min(width-12,x(mark)+3),14)
            }
        }
        TapHandler {
            onTapped: eventPoint => {
                if (!grid.attacks.length) return
                const t = grid.startMs + eventPoint.position.x / graph.width * grid.span
                const shown = grid.attacks.filter(v => v >= grid.startMs && v <= grid.startMs + grid.span)
                if (shown.length) grid.choose(shown.reduce((p,q) => Math.abs(p-t) < Math.abs(q-t) ? p : q))
            }
        }
    }
    Label {
        Layout.fillWidth: true
        id: cursorText
        text: graph.activeFocus && grid.cursor >= 0 ? qsTr("Attaque %1 · %2 ms").arg(grid.cursor+1).arg(grid.attacks[grid.cursor])
              : qsTr("Haut · grille   /   bas · attaques")
        color: Theme.textSecondary
    }
    RowLayout {
        ActionButton { text: qsTr("Zoom ×%1").arg(grid.zoom); onClicked: grid.zoom = grid.zoom === 4 ? 1 : grid.zoom*2 }
        ActionButton { text: qsTr("Tap tempo"); enabled: !grid.pinnedBpm; onClicked: grid.tap(Date.now()) }
        ActionButton { visible: grid.taps.length > 0; text: qsTr("Effacer"); onClicked: { grid.taps = []; grid.tapped = 0 } }
    }
    RowLayout {
        visible: grid.b > grid.a
        enabled: !grid.pinnedBpm && !grid.tapped
        ActionButton { text: "÷2"; onClicked: grid.factor = 0.5 }
        ActionButton { text: "×1"; onClicked: grid.factor = 1 }
        ActionButton { text: "×2"; onClicked: grid.factor = 2 }
        Label { text: qsTr("×%1").arg(Theme.decimal(grid.factor,1)); color: Theme.textSecondary }
    }
    RowLayout {
        visible: grid.a >= 0
        enabled: !grid.keepPhase
        ActionButton { text: "−1 ms"; enabled: grid.first > 0 && grid.offset > -1000; onClicked: --grid.offset }
        Label { text: qsTr("Départ A %1 ms").arg(grid.offset); color: Theme.textPrimary }
        ActionButton { text: "+1 ms"; enabled: grid.offset < 1000; onClicked: ++grid.offset }
    }
    RowLayout {
        visible: grid.b > grid.a
        ActionButton {
            text: grid.pinnedBpm ? qsTr("Libérer BPM") : qsTr("Figer BPM")
            enabled: grid.bpm > 0
            onClicked: grid.pinnedBpm = grid.pinnedBpm ? 0 : grid.bpm
        }
        ActionButton {
            visible: !!grid.frame?.locked
            text: grid.keepPhase ? qsTr("Utiliser A") : qsTr("Garder l’origine")
            onClicked: grid.keepPhase = !grid.keepPhase
        }
    }
    Label {
        text: grid.bpm > 0 ? Theme.decimal(grid.bpm,2) + " BPM" : ""
        color: Theme.textPrimary
    }
    RowLayout {
        visible: grid.b > grid.a && !grid.tapped && !grid.pinnedBpm
        ActionButton { text: "−"; Accessible.name: qsTr("Un temps de moins"); enabled: grid.beats > 1; onClicked: --grid.beats }
        Label { text: qsTr("%1 temps").arg(grid.beats); color: Theme.textPrimary }
        ActionButton { text: "+"; Accessible.name: qsTr("Un temps de plus"); enabled: grid.b-grid.a >= 100*(grid.beats+1); onClicked: ++grid.beats }

    }
    ActionButton {
        objectName: "beat-confirm"
        visible: grid.b > grid.a
        enabled: !grid.controller.beatPending && grid.period >= 100 && grid.bpm >= 1 && grid.first >= 0 && grid.b-grid.a >= 100*grid.beats
        text: qsTr("Confirmer la grille fixe")
        onClicked: grid.controller.applyBeat({mode:"grid",a:grid.a,b:grid.b,count:grid.beats,bpm:grid.bpm,offset:grid.keepPhase ? 0 : grid.offset,keepPhase:grid.keepPhase}, () => grid.live())
    }
    ActionButton { visible: grid.frozen; text: qsTr("Annuler les repères"); onClicked: grid.live() }
}
