import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Shapes
import SCMixer.Style as Styled
import SCMixer.Theme

ColumnLayout {
    id: map
    required property var editor
    spacing: Theme.graphSectionGap

    GridLayout {
        Layout.fillWidth: true
        columns: 8
        columnSpacing: Theme.graphControlGap
        rowSpacing: Theme.graphControlGap
        uniformCellWidths: true
        Repeater {
            model: Math.ceil(map.editor.capacity / 2)
            Button {
                id: cell
                required property int index
                readonly property var span: ({ first: 1 + index * 2, width: Math.min(2, map.editor.capacity - 2 * index) })
                readonly property var mine: map.editor.inputs.map((input, i) => ({input, i})).filter(item => map.editor.overlaps(span, item.input))
                readonly property var others: map.editor.owners(span)
                readonly property bool free: !mine.length && !others.length
                readonly property bool shared: mine.some(item => map.editor.owners(item.input).length > 0)
                readonly property string occupant: mine.length ? mine.map(item => item.input.name || map.editor.previewSource?.inputs?.[item.i]?.displayName || map.editor.channelTitle(item.input)).join(", ")
                    : others.length ? others.map(item => item.sourceName).join(", ") : qsTr("libre")
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.preferredWidth: 1
                Layout.preferredHeight: Theme.listRowHeight
                objectName: "channel-cell-" + span.first
                Accessible.name: map.editor.channelTitle(span) + " · " + occupant
                hoverEnabled: true
                padding: Theme.graphControlGap
                Styled.ToolTip.visible: hovered || visualFocus
                Styled.ToolTip.text: Accessible.name + (shared ? qsTr(" · partagée avec %1").arg(others.map(item => item.sourceName).join(", ")) : "")
                onClicked: {
                    if (mine.length) map.editor.focusRow(mine[0].i)
                    else map.editor.addInput(span)
                }
                contentItem: ColumnLayout {
                    spacing: 0
                    Label {
                        Layout.fillWidth: true
                        text: map.editor.range(cell.span)
                        horizontalAlignment: Text.AlignHCenter
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.fontCaption
                        color: Theme.textPrimary
                    }
                    Label {
                        Layout.fillWidth: true
                        text: cell.occupant
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        font.pixelSize: Theme.fontGraph
                        color: cell.shared ? Theme.stateWarn : Theme.textSecondary
                    }
                }
                background: Rectangle {
                    radius: Theme.radiusSm
                    color: cell.shared ? Theme.cautionBg : cell.mine.length ? Theme.selectionZone3 : cell.free ? "transparent" : Theme.surfaceBase
                    border.color: cell.visualFocus || cell.mine.length && !cell.shared ? Theme.selection : cell.shared ? Theme.stateWarn : Theme.actionBorder
                    border.width: cell.free && !cell.visualFocus ? 0 : 1
                    Shape {
                        visible: cell.free && !cell.visualFocus
                        anchors.fill: parent
                        ShapePath {
                            strokeColor: Theme.actionBorder
                            strokeStyle: ShapePath.DashLine
                            strokeWidth: 1
                            fillColor: "transparent"
                            PathRectangle { x: 1; y: 1; width: cell.width - 2; height: cell.height - 2; radius: Theme.radiusSm }
                        }
                    }
                }
            }
        }
    }
    Flow {
        Layout.fillWidth: true
        spacing: Theme.graphSectionGap
        Repeater {
            model: [{label: qsTr("Cette source"), color: Theme.selection}, {label: qsTr("Libre"), color: Theme.actionBorder},
                    {label: qsTr("Autre source"), color: Theme.textSecondary}, {label: qsTr("Partagée"), color: Theme.stateWarn}]
            Label { required property var modelData; text: "▫ " + modelData.label; color: modelData.color; font.pixelSize: Theme.fontCaption }
        }
    }
}

