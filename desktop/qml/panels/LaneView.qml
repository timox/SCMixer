pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Theme

ColumnLayout {
    id: view
    objectName: "lane-view"
    required property var resources
    required property var client
    required property bool running
    required property var parameters
    signal backRequested()
    signal stageSelected(var lane, var step)
    property var lanes: []
    property string pending: ""
    property string message: ""
    property var undo: null
    property int readId: 0
    property int epoch: 0
    property bool completed: false
    property string readError: ""
    readonly property bool connected: client?.connected === true
    readonly property bool editable: connected && running && !pending && !readError

    function refresh() {
        const read = ++readId
        if (!resources || !connected) return
        resources.readLanes(view, (data, error) => {
            if (read !== readId || !connected) return
            readError = error || ""
            if (error) return
            if (JSON.stringify(lanes) !== JSON.stringify(data)) lanes = data
            if (undo && !lanes.some(l => l.id === undo.lane && l.revision === undo.revision)) undo = null
        })
    }
    function move(lane, step, after, reversing) {
        if (!editable || !lane.moveTargets?.[step.id]?.includes(after)) return
        const connection = epoch
        pending = step.id
        message = qsTr("Déplacement demandé…")
        resources.moveStep(lane.id, step.id, after, lane.revision, view, (reply, error) => {
            if (connection !== epoch) return
            pending = ""
            message = error || ""
            if (!error) {
                const current = lanes.find(l => l.id === lane.id)
                if (current && current.revision <= reply.lane.revision) {
                    ++readId
                    lanes = lanes.map(l => l.id === lane.id ? reply.lane : l)
                    undo = reversing ? null : {lane:lane.id, step:step.id, after:reply.inverse.after, revision:reply.lane.revision}
                }
            }
            refresh()
        })
    }
    function title(lane, step) {
        const catalog = parameters?.[lane.kind]?.[step.stage]
        return catalog?.label || step.plugin?.name || step.model || step.type
    }
    Component.onCompleted: { completed = true; refresh() }
    onConnectedChanged: {
        ++epoch
        ++readId
        pending = ""
        undo = null
        lanes = []
        message = ""
        readError = ""
        if (completed && connected) refresh()
    }
    Connections {
        target: view.client
        function onEventReceived(type, data) {
            if (type === "lanes.changed") view.refresh()
        }
    }

    RowLayout {
        Button { text: qsTr("Retour"); onClicked: view.backRequested() }
        Label { text: qsTr("Couloirs"); color: Theme.text; font.bold: true; Layout.fillWidth: true }
        Button {
            text: qsTr("Annuler le déplacement")
            objectName: "lane-undo"
            enabled: view.editable && !!view.undo
            onClicked: {
                const u = view.undo
                const lane = view.lanes.find(l => l.id === u.lane && l.revision === u.revision)
                if (lane) view.move(lane, lane.steps.find(s => s.id === u.step), u.after, true)
            }
        }
    }
    Label {
        Layout.fillWidth: true
        text: !view.connected ? qsTr("Moteur déconnecté") : view.readError || view.message
        visible: text.length > 0
        color: Theme.warn
        wrapMode: Text.Wrap
    }

    Button {
        visible: view.connected && !!view.readError
        text: qsTr("Relire les couloirs")
        onClicked: view.refresh()
    }

    ListView {
        id: list
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        spacing: 12
        model: view.lanes
        ScrollBar.vertical: ScrollBar {}
        delegate: Column {
            id: laneRow
            required property var modelData
            width: list.width
            spacing: 4
            Label { text: laneRow.modelData.name; color: Theme.text; font.bold: true }
            Flickable {
                id: strip
                width: parent.width
                height: cards.height + 16
                contentWidth: cards.width
                boundsBehavior: Flickable.StopAtBounds
                clip: true
                ScrollBar.horizontal: ScrollBar {}
                property string anchorId: ""
                property var gesture: null
                property real pointerX: 0
                property real pointerY: 0

                function point(card, x, y) {
                    const p = card.mapToItem(strip, x, y)
                    pointerX = p.x
                    pointerY = p.y
                    locate()
                }
                function locate() {
                    anchorId = ""
                    if (!gesture || pointerX < 0 || pointerX > width || pointerY < 0 || pointerY > cards.height) return
                    const x = pointerX + contentX
                    for (let i = 0; i < items.count; ++i) {
                        const card = items.itemAt(i)
                        if (card && x >= card.x && x < card.x + card.width + cards.spacing) {
                            if (gesture.anchors.includes(card.modelData.id)) anchorId = card.modelData.id
                            break
                        }
                    }
                }
                Timer {
                    interval: 35
                    repeat: true
                    running: !!strip.gesture && strip.pointerY >= 0 && strip.pointerY <= cards.height &&
                             strip.pointerX >= 0 && strip.pointerX <= strip.width &&
                             (strip.pointerX < 24 || strip.pointerX > strip.width - 24)
                    onTriggered: {
                        strip.contentX = Math.max(0, Math.min(strip.contentWidth - strip.width,
                            strip.contentX + (strip.pointerX < 24 ? -12 : 12)))
                        strip.locate()
                    }
                }
                Row {
                    id: cards
                    spacing: 6
                    Repeater {
                        id: items
                        model: laneRow.modelData.steps
                        delegate: Button {
                            id: card
                            required property var modelData
                            required property int index
                            readonly property var lane: laneRow.modelData
                            readonly property var anchorsAfter: lane.moveTargets?.[modelData.id] || []
                            objectName: "lane-step-" + modelData.id
                            text: view.title(lane, modelData)
                            flat: !anchorsAfter.length
                            highlighted: view.pending === modelData.id || strip.gesture?.step === modelData.id
                            Accessible.description: anchorsAfter.length ? qsTr("Déplacer par glissement ou avec Alt et les flèches gauche et droite.") : ""
                            ToolTip.visible: hovered && anchorsAfter.length > 0
                            ToolTip.text: Accessible.description
                            onClicked: if (modelData.stage) view.stageSelected(lane, modelData)
                            Keys.onPressed: event => {
                                if (!view.editable || !(event.modifiers & Qt.AltModifier)) return
                                const target = event.key === Qt.Key_Left ? index - 2 : event.key === Qt.Key_Right ? index + 1 : -1
                                const after = lane.steps[target]?.id
                                if (after && anchorsAfter.includes(after)) {
                                    event.accepted = true
                                    view.move(lane, modelData, after, false)
                                }
                            }
                            Rectangle {
                                anchors.right: parent.right
                                height: parent.height
                                width: 3
                                color: Theme.accent
                                visible: strip.anchorId === card.modelData.id
                            }
                            MouseArea {
                                anchors.fill: parent
                                enabled: view.editable && card.anchorsAfter.length > 0
                                preventStealing: true
                                property real startX
                                property real startY
                                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                                onPressed: mouse => {
                                    startX = mouse.x; startY = mouse.y
                                    card.forceActiveFocus()
                                }
                                onPositionChanged: mouse => {
                                    if (!pressed) return
                                    if (!strip.gesture && Math.hypot(mouse.x - startX, mouse.y - startY) >= Qt.styleHints.startDragDistance)
                                        strip.gesture = {step:card.modelData.id, anchors:card.anchorsAfter.filter(id => id !== card.lane.steps[card.index - 1]?.id)}
                                    if (strip.gesture) strip.point(card, mouse.x, mouse.y)
                                }
                                onReleased: mouse => {
                                    if (strip.gesture) {
                                        strip.point(card, mouse.x, mouse.y)
                                        const after = strip.anchorId
                                        strip.gesture = null; strip.anchorId = ""
                                        if (after) view.move(card.lane, card.modelData, after, false)
                                    } else if (containsMouse && card.modelData.stage) view.stageSelected(card.lane, card.modelData)
                                }
                                onCanceled: { strip.gesture = null; strip.anchorId = "" }
                            }
                        }
                    }
                }
            }
        }
    }
}
