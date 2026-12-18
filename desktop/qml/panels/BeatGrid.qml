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
    readonly property int span: 8000
    readonly property real period: b > a ? (b-a)/beats : estimate > 0 ? 60000/estimate : 0
    readonly property int startMs: endMs-span
    function live() {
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
            a = mark
            b = -1
        } else {
            b = mark
            beats = Math.max(1,Math.round((b-a)*estimate/60000))
        }
        graph.requestPaint()
    }
    onFrameChanged: {
        if (!frame) { live(); return }
        if (frozen || frame.time === undefined || frame.mode === "follow") return
        endMs = frame.time
        estimate = frame.bpm
        origin = frame.anchor ?? -1
        const recent = attacks.filter(t => t >= startMs)
        if (frame.mark >= 0 && frame.mark >= startMs && !recent.includes(frame.mark)) recent.push(frame.mark)
        attacks = recent
        if (visible) graph.requestPaint()
    }
    onVisibleChanged: graph.requestPaint()
    onBeatsChanged: graph.requestPaint()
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
            const first = grid.a >= 0 ? grid.a : grid.origin
            if (grid.period >= 100 && first >= 0) {
                c.fillStyle = Theme.focusRing
                const left = first + Math.ceil((grid.startMs-first)/grid.period)*grid.period
                for (let t = left; t <= grid.endMs; t += grid.period)
                    c.fillRect(x(t),0,1,height*0.52)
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
                if (mark < 0) continue
                c.fillRect(x(mark)-1,0,3,height)
                c.fillText(mark === grid.a ? "A" : "B",Math.min(width-12,x(mark)+3),14)
            }
        }
        TapHandler {
            onTapped: eventPoint => {
                if (!grid.attacks.length) return
                const t = grid.startMs + eventPoint.position.x / graph.width * grid.span
                grid.choose(grid.attacks.reduce((p,q) => Math.abs(p-t) < Math.abs(q-t) ? p : q))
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
        visible: grid.b > grid.a
        ActionButton { text: "−"; Accessible.name: qsTr("Un temps de moins"); enabled: grid.beats > 1; onClicked: --grid.beats }
        Label { text: qsTr("%1 temps").arg(grid.beats); color: Theme.textPrimary }
        ActionButton { text: "+"; Accessible.name: qsTr("Un temps de plus"); enabled: grid.period * grid.beats >= 100*(grid.beats+1); onClicked: ++grid.beats }
        Label { text: grid.period > 0 ? Theme.decimal(60000/grid.period,2) + " BPM" : ""; color: Theme.textPrimary }
    }
    ActionButton {
        objectName: "beat-confirm"
        visible: grid.b > grid.a
        enabled: !grid.controller.beatPending && grid.period >= 100
        text: qsTr("Confirmer la grille fixe")
        onClicked: grid.controller.applyBeat({mode:"grid",a:grid.a,b:grid.b,count:grid.beats}, () => grid.live())
    }
    ActionButton { visible: grid.frozen; text: qsTr("Annuler les repères"); onClicked: grid.live() }
}
