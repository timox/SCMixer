import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme
import "SourceInputMap.js" as InputMap

ColumnLayout {
    id: map
    required property var editor
    readonly property int columns: 32
    readonly property color clear: Qt.alpha(Theme.bgInset, 0)
    readonly property var dataModel: InputMap.build(editor.capacity, editor.inputs.map((input, i) =>
        Object.assign({}, input, {displayName: input.name || editor.previewSource?.inputs?.[i]?.displayName || editor.channelTitle(input)})),
        editor.otherInputs, editor.device?.pairAlignment, editor.device?.allowMono !== false)
    readonly property string sourceName: editor.previewSource?.displayName || editor.source?.displayName
        || editor.source?.name || qsTr("cette source")
    spacing: Theme.graphControlGap

    function fill(kind) {
        if (kind === "shared") return Theme.cautionBg
        if (kind === "mine") return Theme.selectionZone3
        return kind === "other" ? Theme.bgRaised : Theme.bgInset
    }
    function outline(kind) {
        if (kind === "shared") return Theme.warn
        if (kind === "mine") return Theme.accent
        return kind === "other" ? Theme.borderStrong : Theme.bgInset
    }
    function actionHint(proposal) {
        if (!proposal) return qsTr("Aucune paire libre ici. L’ajout mono est indisponible.")
        if (proposal.width === 1)
            return qsTr("Canal %1 libre sans voisin disponible · + Mono dans %2").arg(proposal.first).arg(sourceName)
        return qsTr("%1 libre · clic : ajouter « %2 » à %3").arg(editor.range(proposal))
            .arg(editor.channelTitle(proposal)).arg(sourceName)
    }
    function cellHint(channel, bar) {
        const cell = dataModel.channels[channel - 1]
        if (!cell) return ""
        if (cell.kind === "free") return actionHint(cell.proposal)
        const range = bar ? editor.range({first: bar.fullFirst, width: bar.fullWidth}) : String(channel)
        let hint = range + " · " + cell.label
        if (cell.kind === "shared") hint += qsTr(" · partagée avec %1").arg(cell.owners.join(", "))
        if (cell.kind === "other" && cell.proposal)
            hint += qsTr(" · ajouter « %1 » en partage").arg(editor.channelTitle(cell.proposal))
        return hint
    }
    function activate(channel) {
        const item = dataModel.channels[channel - 1]
        if (!item) return
        if (item.ownIndex >= 0) editor.focusRow(item.ownIndex)
        else if (item.proposal) editor.addInput(item.proposal)
    }

    Flow {
        Layout.fillWidth: true
        spacing: Theme.graphControlGap
        Label {
            text: qsTr("Libres")
            height: Theme.inputMapChipHeight
            verticalAlignment: Text.AlignVCenter
            color: Theme.textPrimary
            font.weight: Font.DemiBold
            font.pixelSize: Theme.fontSmall
        }
        Repeater {
            model: map.dataModel.freeRanges.length
            Item {
                id: chip
                required property int index
                readonly property var modelData: map.dataModel.freeRanges[index]
                width: button.implicitWidth
                height: Theme.inputMapChipHeight
                Button {
                    id: button
                    anchors.fill: parent
                    objectName: "free-range-" + chip.modelData.first
                    enabled: !!chip.modelData.proposal
                    Accessible.name: qsTr("Plage libre %1 · %2").arg(numbers.text).arg(count.text)
                    Accessible.description: map.actionHint(chip.modelData.proposal)
                    horizontalPadding: Theme.graphSectionGap
                    verticalPadding: 0
                    onClicked: map.editor.addInput(chip.modelData.proposal)
                    contentItem: Row {
                        spacing: Theme.graphControlGap
                        Label {
                            id: numbers
                            anchors.verticalCenter: parent.verticalCenter
                            text: map.editor.range(chip.modelData)
                            color: Theme.textPrimary
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.fontMonoNormal
                        }
                        Label {
                            id: count
                            anchors.verticalCenter: parent.verticalCenter
                            text: chip.modelData.width === 1 ? qsTr("· mono") : qsTr("· %1 canaux").arg(chip.modelData.width)
                            color: Theme.textSecondary
                            font.pixelSize: Theme.fontCaption
                        }
                    }
                    background: Rectangle {
                        radius: Theme.radiusSmall
                        color: map.clear
                        border.color: button.visualFocus ? Theme.focusRing : Theme.ok
                        border.width: button.visualFocus ? Theme.graphStroke : Theme.graphFrameStroke
                    }
                }
                HoverHandler { id: chipHover }
                Styled.ToolTip.visible: chipHover.hovered || button.visualFocus
                Styled.ToolTip.text: button.Accessible.description
            }
        }
        Label {
            text: (map.dataModel.pairCount > 1 ? qsTr("· %1 paires stéréo possibles")
                                                : qsTr("· %1 paire stéréo possible")).arg(map.dataModel.pairCount)
            height: Theme.inputMapChipHeight
            verticalAlignment: Text.AlignVCenter
            font.pixelSize: Theme.fontCaption
            color: Theme.textSecondary
        }
    }

    Rectangle {
        id: grid
        objectName: "input-channel-grid"
        Layout.fillWidth: true
        implicitHeight: contents.implicitHeight + 2 * Theme.graphSectionGap
        radius: Theme.radiusSmall
        color: Theme.bgInset
        Accessible.role: Accessible.Table
        Accessible.name: qsTr("Carte des %1 entrées").arg(map.editor.capacity)
        Accessible.description: qsTr("Flèches pour choisir un canal, Entrée pour agir.")
        activeFocusOnTab: true
        property int currentChannel: 1
        property int hoveredChannel: 0
        readonly property int inspected: hoveredChannel || (activeFocus ? currentChannel : 0)
        readonly property var candidate: map.dataModel.channels[inspected - 1]
        readonly property var preview: candidate?.kind === "free" ? candidate.proposal : null

        Keys.onPressed: event => {
            let channel = currentChannel
            switch (event.key) {
            case Qt.Key_Left: --channel; break
            case Qt.Key_Right: ++channel; break
            case Qt.Key_Up: channel -= map.columns; break
            case Qt.Key_Down: channel += map.columns; break
            case Qt.Key_Enter:
            case Qt.Key_Return:
            case Qt.Key_Space:
                map.activate(currentChannel)
                event.accepted = true
                return
            default: return
            }
            hoveredChannel = 0
            currentChannel = Math.max(1, Math.min(map.editor.capacity, channel))
            event.accepted = true
        }
        Connections {
            target: map.editor
            function onCapacityChanged() {
                grid.currentChannel = Math.max(1, Math.min(map.editor.capacity, grid.currentChannel))
                grid.hoveredChannel = 0
            }
        }
        Styled.ToolTip {
            id: channelTip
            objectName: "channel-map-tooltip"
            parent: grid
            closePolicy: Popup.NoAutoClose
            readonly property int index: Math.max(0, grid.inspected - 1)
            readonly property var rowData: map.dataModel.rows[Math.floor(index / map.columns)]
            readonly property var bar: rowData?.bars.find(item => grid.inspected >= item.first && grid.inspected < item.first + item.width)
            visible: grid.visible && grid.inspected > 0 && !!grid.candidate
            text: map.cellHint(grid.inspected, bar)
            padding: Theme.graphControlGap
            horizontalPadding: Theme.graphSectionGap
            margins: Theme.graphControlGap
            width: Math.min(grid.width, Math.ceil(hintMetrics.advanceWidth(text)) + leftPadding + rightPadding)
            x: Math.max(0, Math.min(grid.width - width, contents.x + contents.gutter + (index % map.columns) * contents.step))
            y: contents.y + ruler.height + contents.spacing
               + Math.floor(index / map.columns) * (Theme.inputMapRowHeight + contents.spacing)
               + Theme.inputMapRowHeight + Theme.graphControlGap
            FontMetrics { id: hintMetrics; font.family: channelTip.font.family; font.pixelSize: Theme.fontCaption }
            contentItem: Label {
                text: channelTip.text
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontCaption
                color: Theme.textPrimary
            }
            background: Rectangle {
                color: Theme.bgRaised
                border.color: Theme.controlBorder
                radius: Theme.radiusSmall
            }
        }
        Column {
            id: contents
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Theme.graphSectionGap
            spacing: Theme.inputMapRowGap
            readonly property real gutter: Theme.inputMapNumberWidth + Theme.inputMapColumnGap
            readonly property real step: Math.max(0, width - gutter) / map.columns
            Item {
                id: ruler
                width: parent.width
                height: rulerMetrics.height
                FontMetrics { id: rulerMetrics; font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoSmall }
                Repeater {
                    model: Math.ceil(Math.min(map.columns, map.editor.capacity) / 4)
                    Label {
                        required property int index
                        x: contents.gutter + 4 * index * contents.step
                        text: 1 + 4 * index
                        color: Theme.textSecondary
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.fontMonoSmall
                    }
                }
            }
            Repeater {
                model: map.dataModel.rows.length
                Item {
                    id: row
                    required property int index
                    readonly property var modelData: map.dataModel.rows[index]
                    objectName: "channel-row-" + modelData.first
                    Accessible.role: Accessible.Row
                    Accessible.name: map.editor.channelTitle(modelData)
                    width: contents.width
                    height: Theme.inputMapRowHeight
                    Label {
                        width: Theme.inputMapNumberWidth
                        height: parent.height
                        horizontalAlignment: Text.AlignRight
                        verticalAlignment: Text.AlignVCenter
                        color: Theme.textSecondary
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.fontMonoSmall
                        text: row.modelData.first
                    }
                    Item {
                        id: track
                        x: contents.gutter
                        width: row.modelData.width * contents.step
                        height: parent.height
                        Repeater {
                            model: row.modelData.width
                            Item {
                                required property int index
                                readonly property int channel: row.modelData.first + index
                                x: index * contents.step
                                width: contents.step
                                height: track.height
                                Rectangle {
                                    visible: parent.channel % 2 === 1
                                    height: parent.height
                                    width: Theme.graphFrameStroke
                                    color: Theme.borderStrong
                                    opacity: Theme.graphInactiveOpacity
                                }
                                Rectangle {
                                    visible: map.dataModel.channels[parent.channel - 1]?.kind === "free"
                                    anchors.centerIn: parent
                                    width: Theme.inputMapDotSize
                                    height: width
                                    radius: width / 2
                                    color: Theme.borderStrong
                                }
                            }
                        }
                        Repeater {
                            model: row.modelData.bars
                            Rectangle {
                                id: occupation
                                required property var modelData
                                objectName: "channel-bar-" + modelData.first
                                readonly property string kind: modelData.kind
                                x: (modelData.first - row.modelData.first) * contents.step
                                y: Theme.graphFrameStroke
                                width: modelData.width * contents.step
                                height: track.height - 2 * y
                                clip: true
                                color: map.fill(kind)
                                border.color: map.outline(kind)
                                radius: Theme.radiusSmall
                                Repeater {
                                    model: occupation.modelData.starts
                                    Rectangle {
                                        required property int modelData
                                        x: (modelData - occupation.modelData.first) * contents.step
                                        y: Theme.occupationInset
                                        width: Theme.graphFrameStroke
                                        height: occupation.height - 2 * y
                                        color: Theme.bgPanel
                                    }
                                }
                                Label {
                                    anchors.fill: parent
                                    anchors.leftMargin: Theme.graphControlGap
                                    anchors.rightMargin: Theme.graphFrameStroke
                                    horizontalAlignment: Text.AlignLeft
                                    verticalAlignment: Text.AlignVCenter
                                    font.weight: Font.DemiBold
                                    font.pixelSize: Theme.fontCaption
                                    elide: Text.ElideRight
                                    textFormat: Text.PlainText
                                    text: occupation.kind === "shared" ? qsTr("%1 · partagée").arg(occupation.modelData.label)
                                        : occupation.kind === "other" && occupation.modelData.pairCount > 1
                                          ? qsTr("%1 · %2 paires").arg(occupation.modelData.label).arg(occupation.modelData.pairCount)
                                          : occupation.modelData.label
                                    color: occupation.kind === "mine" ? Theme.accent : occupation.kind === "shared" ? Theme.warn : Theme.textPrimary
                                }
                            }
                        }
                        Rectangle {
                            readonly property int first: grid.preview ? Math.max(row.modelData.first, grid.preview.first) : 0
                            readonly property int end: grid.preview ? Math.min(row.modelData.first + row.modelData.width,
                                grid.preview.first + grid.preview.width) : 0
                            visible: end > first
                            x: (first - row.modelData.first) * contents.step
                            width: Math.max(0, end - first) * contents.step
                            y: Theme.graphFrameStroke
                            height: track.height - 2 * y
                            radius: Theme.radiusSmall
                            color: map.clear
                            border.color: Theme.ok
                        }
                        Repeater {
                            model: row.modelData.width
                            Item {
                                id: cell
                                required property int index
                                readonly property int channel: row.modelData.first + index
                                readonly property bool focused: grid.activeFocus && grid.currentChannel === channel
                                readonly property string hint: map.cellHint(channel,
                                    row.modelData.bars.find(bar => channel >= bar.first && channel < bar.first + bar.width))
                                objectName: "channel-cell-" + channel
                                x: index * contents.step
                                width: contents.step
                                height: track.height
                                Accessible.role: Accessible.Cell
                                Accessible.name: qsTr("Canal %1 · %2").arg(channel).arg(hint)
                                Accessible.focusable: true
                                Accessible.focused: focused
                                Accessible.onPressAction: {
                                    grid.currentChannel = channel
                                    grid.forceActiveFocus()
                                    map.activate(channel)
                                }
                                Rectangle {
                                    visible: cell.focused
                                    anchors.fill: parent
                                    color: map.clear
                                    radius: Theme.radiusSmall
                                    border.color: Theme.focusRing
                                    border.width: Theme.graphStroke
                                }
                                MouseArea {
                                    id: mouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onPositionChanged: grid.hoveredChannel = cell.channel
                                    onEntered: grid.hoveredChannel = cell.channel
                                    onExited: if (grid.hoveredChannel === cell.channel) grid.hoveredChannel = 0
                                    onClicked: {
                                        grid.currentChannel = cell.channel
                                        grid.forceActiveFocus(Qt.MouseFocusReason)
                                        map.activate(cell.channel)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    Item {
        id: legend
        Layout.fillWidth: true
        implicitHeight: Math.max(keys.implicitHeight, help.y + help.height)
        Flow {
            id: keys
            width: parent.width
            spacing: Theme.graphSectionGap
            Repeater {
                model: [{kind: "mine", label: qsTr("Cette source")}, {kind: "other", label: qsTr("Autre source")},
                    {kind: "shared", label: qsTr("Partagée (possible, à éviter)")}, {kind: "free", label: qsTr("Libre (vide)")}]
                Row {
                    id: key
                    required property var modelData
                    spacing: Theme.graphControlGap
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Theme.graphRowGap
                        height: Theme.fontMonoSmall
                        radius: Theme.radiusTag
                        color: map.fill(key.modelData.kind)
                        border.color: map.outline(key.modelData.kind)
                        Rectangle {
                            anchors.centerIn: parent
                            visible: key.modelData.kind === "free"
                            width: Theme.inputMapDotSize
                            height: width
                            radius: width / 2
                            color: Theme.borderStrong
                        }
                    }
                    Label { text: key.modelData.label; color: Theme.textSecondary; font.pixelSize: Theme.fontCaption }
                }
            }
        }
        Label {
            id: help
            width: Math.min(implicitWidth, legend.width)
            x: legend.width - width
            y: x >= keys.childrenRect.width + Theme.graphSectionGap ? 0 : keys.implicitHeight + Theme.graphControlGap
            horizontalAlignment: Text.AlignRight
            wrapMode: Text.Wrap
            text: qsTr("Survol d’un vide : la paire qui serait ajoutée · clic : l’ajouter")
            color: Theme.textSecondary
            font.pixelSize: Theme.fontCaption
        }
    }
}
