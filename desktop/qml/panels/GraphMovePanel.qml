import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Theme
import SCMixer.Style as Styled
import "../controls"

Pane {
    id: move
    objectName: "graph-move-panel"
    required property var resource
    required property bool available
    required property string revision
    required property var modelIndex
    property string phase: ""
    property string block: ""
    property string baseRevision: ""
    property var targets: []
    property int index: -1
    property var preview: null
    property var inverse: null
    property string message: ""
    property int serial: 0
    property bool confirmOnReply: false
    property var denials: ({})
    readonly property var target: targets[index]
    readonly property var consequences: preview?.consequences || []
    readonly property bool blocked: consequences.some(c => c.severity === "blocking")
    readonly property int warnings: consequences.filter(c => c.severity === "warning").length
    readonly property string phrase: target ? qsTr("Placer %1 · %2").arg(blockLabel).arg(target.label || target.kind) : ""
    readonly property string blockLabel: modelIndex.byId.get(block)?.label || block
    readonly property bool busy: phase === "pending"
    visible: phase !== ""
    padding: Theme.graphFramePadding
    background: Rectangle { color: Theme.surfaceRaised; radius: Theme.radiusLg; border.color: Theme.controlBorder }

    function clear() {
        ++serial
        delay.stop(); toast.stop()
        phase = ""; block = ""; index = -1; targets = []; preview = null
        inverse = null; message = ""; confirmOnReply = false
    }
    function fail(reason) { clear(); phase = "error"; message = reason }
    function conflict() {
        fail(qsTr("La topologie a changé pendant le déplacement."))
        resource.refresh()
    }
    function call(step, done) {
        const token = ++serial
        const fields = {revision:baseRevision,block:block}
        if (step !== "targets") fields.target = target
        resource.moveBlock(step,fields,move,(body,error,code) => {
            if (token !== serial) return
            if (error || code) {
                if (code === "LANE_CHANGED") conflict()
                else fail(error || code)
            } else done(body)
        })
    }
    function begin(id, selectFirst) {
        if (!available || busy || !id) return
        clear(); block = id; baseRevision = revision; phase = "loading"
        call("targets", body => {
            targets = body.targets || []
            if (!targets.length) {
                const reason = body.reason || qsTr("Aucune cible disponible.")
                denials = Object.assign({},denials,{[block]:reason})
                fail(reason); return
            }
            phase = "choosing"
            if (selectFirst) choose(selectFirst < 0 ? targets.length - 1 : 0, true)
        })
    }
    function choose(i, immediate) {
        if (!["choosing","preview"].includes(phase)) return
        if (index === i && (preview || delay.running)) return
        ++serial; delay.stop(); index = i; preview = null; confirmOnReply = false
        phase = "choosing"
        if (target) {
            if (immediate) requestPreview()
            else delay.restart()
        }
    }
    function cycle(direction) {
        if (targets.length && ["choosing","preview"].includes(phase))
            choose((index + direction + targets.length) % targets.length,true)
    }
    function requestPreview() {
        call("preview", body => {
            preview = body; phase = "preview"
            if (confirmOnReply) confirm()
        })
    }
    function confirm() {
        if (!target) { clear(); return }
        if (!preview) {
            confirmOnReply = true
            if (delay.running) { delay.stop(); requestPreview() }
            return
        }
        if (blocked) { clear(); return }
        phase = "confirm"; applyButton.forceActiveFocus()
    }
    function apply() {
        if (phase !== "confirm" || blocked || !available) return
        phase = "pending"
        call("apply", body => {
            if (!body.topology?.revision) { fail(qsTr("Le moteur n’a pas confirmé le déplacement.")); resource.refresh(); return }
            const name = blockLabel
            clear(); inverse = body.inverse; baseRevision = body.topology.revision
            message = qsTr("%1 déplacé").arg(name); phase = "done"; toast.restart()
        })
    }
    function undo() {
        if (!inverse || phase !== "done" || !available) return
        if (baseRevision !== revision) { conflict(); return }
        const previous = inverse
        clear(); block = previous.block; baseRevision = revision
        targets = [previous.target]; phase = "choosing"; choose(0,true); confirm()
    }
    onAvailableChanged: if (!available && phase) clear()
    onRevisionChanged: {
        denials = ({})
        if (phase && !busy && phase !== "done" && phase !== "error" && revision !== baseRevision) conflict()
    }
    Timer { id: delay; interval: Theme.graphPreviewDelay; onTriggered: move.requestPreview() }
    Timer { id: toast; interval: Theme.toastDuration; onTriggered: move.clear() }
    contentItem: ColumnLayout {
        spacing: Theme.graphControlGap
        Label {
            id: statusLabel
            Layout.fillWidth: true
            color: move.phase === "error" ? Theme.stateDangerText : move.busy ? Theme.stateWarn : Theme.textPrimary
            wrapMode: Text.Wrap
            text: move.message || (move.busy ? qsTr("Déplacement demandé…")
                : move.phrase ? move.phrase + qsTr(" · %1 avertissement(s)").arg(move.warnings)
                : qsTr("Déplacer %1").arg(move.blockLabel))
            Accessible.name: text
            onTextChanged: if (move.visible && statusLabel.text) Accessible.announce(statusLabel.text, Accessible.Polite)
        }
        Styled.ComboBox {
            objectName: "graph-move-target"
            Layout.fillWidth: true
            visible: move.targets.length > 0 && ["choosing","preview"].includes(move.phase)
            model: move.targets
            textRole: "label"
            currentIndex: move.index
            Accessible.name: qsTr("Cible du déplacement")
            onActivated: i => move.choose(i,true)
        }
        Repeater {
            model: ["confirm","preview"].includes(move.phase) ? move.consequences : []
            Label {
                required property var modelData
                Layout.fillWidth: true; wrapMode: Text.Wrap
                color: modelData.severity === "blocking" ? Theme.stateDangerText : modelData.severity === "warning" ? Theme.stateWarn : Theme.textSecondary
                text: (modelData.severity === "warning" ? "● " : "") + (modelData.text || modelData.code)
            }
        }
        Flow {
            Layout.fillWidth: true
            spacing: Theme.graphControlGap
            ActionButton {
                id: applyButton
                objectName: "graph-move-apply"
                visible: move.phase === "confirm" || move.phase === "preview"
                enabled: !move.blocked
                label: move.phase === "confirm" ? qsTr("Appliquer") : qsTr("Confirmer…")
                onClicked: move.phase === "confirm" ? move.apply() : move.confirm()
            }
            ActionButton { visible: move.phase === "done" && !!move.inverse; label: qsTr("Annuler le déplacement"); onClicked: move.undo() }
            ActionButton {
                visible: !move.busy
                label: move.phase === "done" || move.phase === "error" ? qsTr("Fermer") : qsTr("Annuler")
                onClicked: move.clear()
            }
        }
    }
}
