pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"
import "../controls/Contract.js" as Contract
import "../dsp"

// Surface X/Y posée sur un lien de la carte : un réglage du couloir par axe. Elle ne garde aucune valeur, le point
// suit les réglages d'où qu'ils bougent. Clic droit : axes et retrait. Le titre déplace la carte.
Rectangle {
    id: pad
    required property var view
    required property var node
    signal dragMoved(point delta)
    signal dragEnded(bool commit)
    readonly property var row: view.rowOf(node.owner)
    readonly property var choices: view.padChoices(row)
    readonly property var stored: view.pads[node.point] || ({})
    readonly property var across: choice("x")
    readonly property var up: choice("y")
    readonly property bool ready: view.adjustable && (across || up)
    objectName: "lane-pad-" + node.point
    radius: Theme.radiusCard
    color: Theme.bgRaised
    border.color: surface.activeFocus ? Theme.focusRing : Theme.borderHairline
    border.width: surface.activeFocus ? Theme.focusRingWidth : 1

    function choice(axis) {
        return choices.find(c => c.id === stored[axis]) || null
    }
    // Dernières valeurs demandées pendant un geste : revenir à la valeur confirmée est aussi une demande, tant que la
    // précédente n'est pas confirmée.
    property var asked: ({})
    // Un seul envoi quand les deux axes règlent la même étape.
    function send(x, y) {
        const edits = []
        for (const [choice, value] of [[across, x], [up, y]]) {
            if (!choice || value === undefined || value === (asked[choice.id] ?? choice.value)) continue
            asked[choice.id] = value
            const part = choice.variable || choice.step.type === "faust" ? "values" : "settings"
            let one = edits.find(e => e.step.id === choice.step.id)
            if (!one) edits.push(one = {step: choice.step, fields: {}})
            one.fields[part] = Object.assign({}, one.fields[part], {[choice.key]: value})
        }
        // Réglages et variables d'un même effet passent par deux demandes, comme dans l'inspecteur.
        for (const {step, fields} of edits)
            for (const part of Object.keys(fields))
                view.edit(row, step, {[part]: fields[part]}, false)
    }

    // Course, unité et pas du réglage, comme son potentiomètre.
    component Axis: RangeControl {
        property var source: null
        visible: false
        dragArea: false
        from: source?.field.min ?? 0
        to: source?.field.max ?? 1
        stepSize: source?.field.step || 0
        scale: source?.field.scale || "linear"
        unit: source?.field.unit || ""
        confirmedValue: source?.value ?? 0
        formatter: value => {
            const played = Contract.played(source?.field, source?.step.settings, value)
            return played ? Theme.formatValue(played.value, played.unit, 0) : Theme.formatValue(value, unit, stepSize)
        }
    }
    Axis { id: xAxis; source: pad.across }
    Axis { id: yAxis; source: pad.up }
    // Un appui de flèche avance d'un cinquantième de la course, et d'un pas du réglage au moins.
    function nudge(axis, way) {
        if (!axis.source || !way) return undefined
        const next = axis.positionToValue(axis.position + way / 50)
        return next !== axis.confirmedValue ? next : axis.clampValue(axis.confirmedValue + way * axis.stepSize)
    }
    // Fiche DSP du traitement réglé par un axe.
    component AxisSheet: DspSheetButton {
        property var source: null
        visible: false
        stage: source?.step.stage || source?.step.effect || ""
        descriptors: source ? pad.view.stepDescriptor(pad.row?.lane, source.step) || ({}) : ({})
        value: source?.step.values || source?.step.settings || ({})
        appliedVariant: source?.step.variant || null
        dspLibrary: pad.view.dspLibrary
        dspTarget: ({scope: "lane", targetId: pad.row?.owner.id || ""})
        context: ({width: pad.row?.lane.width, targetLabel: pad.row?.title})
    }
    AxisSheet { id: xSheet; objectName: "lane-pad-sheet-x"; source: pad.across }
    AxisSheet { id: ySheet; objectName: "lane-pad-sheet-y"; source: pad.up }

    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: eventPoint => menu.popup(pad, eventPoint.position)
    }
    LaneMapMenu {
        id: menu
        LaneMapMenuItem {
            text: qsTr("Ajouter depuis la bibliothèque…")
            onTriggered: pad.view.openLibraryAt(pad.node.owner, [pad.node.after === "entry" ? null : pad.node.after])
        }
        LaneMapMenuItem {
            objectName: "lane-pad-axes-" + pad.node.point
            text: qsTr("Choisir les réglages…")
            onTriggered: axes.open()
        }
        LaneMapMenuItem {
            enabled: !!pad.across
            text: qsTr("Fiche DSP · %1").arg(pad.across?.label ?? qsTr("axe horizontal"))
            onTriggered: xSheet.openDspSheet(false)
        }
        LaneMapMenuItem {
            enabled: !!pad.up
            text: qsTr("Fiche DSP · %1").arg(pad.up?.label ?? qsTr("axe vertical"))
            onTriggered: ySheet.openDspSheet(false)
        }
        LaneMapMenuItem {
            objectName: "lane-pad-remove-" + pad.node.point
            text: qsTr("Retirer la surface")
            onTriggered: pad.view.setPad(pad.node.point, null)
        }
    }
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Theme.space2
        spacing: Theme.space1
        Text {
            Layout.fillWidth: true
            text: pad.across || pad.up ? [pad.across, pad.up].filter(Boolean).map(c => c.name).join(" × ") : qsTr("Surface X/Y")
            color: Theme.accent
            font.pixelSize: Theme.fontCaption
            elide: Text.ElideRight
            HoverHandler { cursorShape: Qt.SizeAllCursor }
            DragHandler {
                target: null
                onActiveChanged: if (!active) pad.dragEnded(true)
                onActiveTranslationChanged: if (active) pad.dragMoved(Qt.point(centroid.scenePosition.x - centroid.scenePressPosition.x,
                                                                              centroid.scenePosition.y - centroid.scenePressPosition.y))
            }
            TapHandler { onDoubleTapped: axes.open() }
        }
        Rectangle {
            id: surface
            objectName: "lane-pad-surface-" + pad.node.point
            visible: !pad.view.compactCards
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: Theme.bgInset
            radius: Theme.radiusSmall
            opacity: pad.ready ? 1 : Theme.bypassedOpacity
            activeFocusOnTab: true
            Accessible.role: Accessible.Slider
            Accessible.name: qsTr("Surface X/Y · %1").arg(values.text)
            // Pendant un geste, le point suit la main ; sinon il montre les valeurs confirmées par le moteur.
            readonly property real px: area.pressed && pad.across ? area.x01 : xAxis.position
            readonly property real py: area.pressed && pad.up ? area.y01 : yAxis.position
            Keys.onPressed: event => {
                const step = {[Qt.Key_Left]: [-1, 0], [Qt.Key_Right]: [1, 0], [Qt.Key_Down]: [0, -1], [Qt.Key_Up]: [0, 1]}[event.key]
                if (!step || !pad.ready) return
                event.accepted = true
                pad.asked = ({})
                pad.send(pad.nudge(xAxis, step[0]), pad.nudge(yAxis, step[1]))
            }
            Rectangle { x: point.x + point.width / 2; width: 1; height: parent.height; color: Theme.borderStrong; visible: !!pad.across }
            Rectangle { y: point.y + point.height / 2; height: 1; width: parent.width; color: Theme.borderStrong; visible: !!pad.up }
            Rectangle {
                id: point
                visible: !!pad.across || !!pad.up
                width: Theme.space3
                height: width
                radius: width / 2
                color: Theme.accent
                x: (pad.across ? surface.px : 0.5) * (surface.width - width)
                y: (1 - (pad.up ? surface.py : 0.5)) * (surface.height - height)
            }
            MouseArea {
                id: area
                anchors.fill: parent
                enabled: pad.ready
                preventStealing: true
                property real x01: 0
                property real y01: 0
                function follow(mouse) {
                    x01 = Math.max(0, Math.min(1, (mouse.x - point.width / 2) / Math.max(1, width - point.width)))
                    y01 = 1 - Math.max(0, Math.min(1, (mouse.y - point.height / 2) / Math.max(1, height - point.height)))
                    pad.send(xAxis.positionToValue(x01), yAxis.positionToValue(y01))
                }
                onPressed: mouse => { surface.forceActiveFocus(); pad.asked = ({}); follow(mouse) }
                onPositionChanged: mouse => { if (pressed) follow(mouse) }
            }
            Styled.Button {
                anchors.centerIn: parent
                visible: !pad.across && !pad.up
                enabled: pad.choices.length > 0
                text: pad.choices.length ? qsTr("Choisir les réglages…") : qsTr("Ajoutez un traitement")
                onClicked: axes.open()
            }
        }
        Text {
            id: values
            objectName: "lane-pad-values-" + pad.node.point
            visible: !pad.view.compactCards && (!!pad.across || !!pad.up)
            Layout.fillWidth: true
            text: [pad.across ? "X " + xAxis.valueText : "", pad.up ? "Y " + yAxis.valueText : ""].filter(Boolean).join("  ·  ")
            color: Theme.textSecondary
            font.pixelSize: Theme.fontCaption
            elide: Text.ElideRight
        }
    }
    Styled.Dialog {
        id: axes
        objectName: "lane-pad-dialog"
        parent: Overlay.overlay
        anchors.centerIn: parent
        title: qsTr("Surface X/Y")
        help: qsTr("Chaque axe règle un traitement ajouté dans ce couloir.")
        contentItem: GridLayout {
            columns: 2
            columnSpacing: Theme.space2
            rowSpacing: Theme.space2
            Repeater {
                model: [["x", qsTr("Horizontal")], ["y", qsTr("Vertical")]]
                delegate: Styled.ComboBox {
                    id: axisChoice
                    required property var modelData
                    required property int index
                    objectName: "lane-pad-axis-" + modelData[0]
                    Layout.row: index
                    Layout.column: 1
                    Layout.preferredWidth: Theme.laneCardWidth * 2
                    Accessible.name: modelData[1]
                    model: [qsTr("Aucun")].concat(pad.choices.map(c => c.label))
                    currentIndex: 1 + pad.choices.findIndex(c => c.id === pad.stored[axisChoice.modelData[0]])
                    onActivated: chosen => pad.view.setPad(pad.node.point,
                        Object.assign({}, pad.stored, {[modelData[0]]: chosen ? pad.choices[chosen - 1].id : ""}))
                }
            }
            Label { Layout.row: 0; Layout.column: 0; text: qsTr("Horizontal"); color: Theme.textPrimary }
            Label { Layout.row: 1; Layout.column: 0; text: qsTr("Vertical"); color: Theme.textPrimary }
        }
        footer: Styled.DialogButtonBox {
            ActionButton { text: qsTr("Fermer"); DialogButtonBox.buttonRole: DialogButtonBox.RejectRole }
        }
    }
}
