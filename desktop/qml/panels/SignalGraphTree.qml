pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Theme
import "../controls"
import "GraphNavigation.js" as Nav

ListView {
    id: tree
    required property var modelIndex
    required property var trail
    required property var folded
    signal picked(string id)
    signal foldRequested(string id)
    readonly property var rows: visible ? Nav.treeRows(modelIndex, folded) : []
    readonly property var pathRows: trail.map(entry => rows.findIndex(row => row.entry.item.id === entry.item.id))
    readonly property real indent: Math.min(Theme.graphFramePadding + Theme.graphControlGap,
        Math.floor(width / (3 * Math.max(1, rows.reduce((depth, row) => Math.max(depth, row.branches.length), 0)))))
    model: rows
    clip: true
    reuseItems: true
    ScrollBar.vertical: ScrollBar {}
    function reveal(id) {
        const pos = rows.findIndex(row => row.entry.item.id === id)
        if (pos < 0) return
        positionViewAtIndex(pos, ListView.Contain)
        const rowHeight = itemAtIndex(pos)?.height || Theme.graphNodeHeight
        const first = pathRows.find(index => index >= 0 && index < pos && (pos - index + 1) * rowHeight <= height)
        if (first !== undefined) positionViewAtIndex(first, ListView.Contain)
        positionViewAtIndex(pos, ListView.Contain)
    }
    delegate: ItemDelegate {
        id: line
        required property var modelData
        required property int index
        implicitWidth: tree.width
        width: tree.width
        height: Math.max(implicitHeight, Theme.graphNodeHeight)
        readonly property var entry: modelData.entry
        objectName: "sc-tree-node-" + entry.item.id
        leftPadding: Theme.graphControlGap + modelData.branches.length * tree.indent
        Accessible.name: entry.label
        readonly property bool chosen: tree.trail[tree.trail.length - 1]?.item.id === entry.item.id
        Accessible.selected: chosen
        onClicked: tree.picked(entry.item.id)
        background: Rectangle {
            color: line.chosen ? Theme.surfaceRaised : Nav.zone(line.entry, tree.trail, Theme)
            border.color: line.visualFocus ? Theme.focusRing : line.chosen ? Theme.accent : "transparent"
            radius: Theme.radiusSm
            Row {
                x: Theme.graphControlGap
                height: parent.height
                Repeater {
                    model: line.modelData.branches
                    delegate: Item {
                        id: branch
                        required property int index
                        required property bool modelData
                        readonly property bool elbow: index === line.modelData.branches.length - 1
                        readonly property int nextOnPath: tree.pathRows[index + 1] ?? -1
                        readonly property bool onPath: line.index > tree.pathRows[index] && line.index <= nextOnPath
                        width: tree.indent
                        height: line.height
                        Rectangle {
                            x: Math.floor(parent.width / 2)
                            width: Theme.graphFrameStroke
                            height: branch.elbow && !branch.modelData ? Math.floor(parent.height / 2) + 1 : parent.height
                            visible: branch.elbow || branch.modelData
                            color: Theme.controlBorder
                            Rectangle {
                                width: parent.width
                                height: line.index === branch.nextOnPath ? Math.floor(branch.height / 2) + 1 : parent.height
                                visible: branch.onPath
                                color: Theme.accent
                            }
                        }
                        Rectangle {
                            x: Math.floor(parent.width / 2)
                            y: Math.floor(parent.height / 2)
                            width: parent.width - x
                            height: Theme.graphFrameStroke
                            visible: branch.elbow
                            color: line.index === branch.nextOnPath ? Theme.accent : Theme.controlBorder
                        }
                    }
                }
            }
            Rectangle {
                x: line.leftPadding + Math.floor(tree.indent / 2)
                y: Math.floor(line.height / 2)
                width: Theme.graphFrameStroke
                height: line.height - y
                visible: line.modelData.hasChildren && !tree.folded[line.entry.item.id]
                color: tree.pathRows.indexOf(line.index) >= 0 && !line.chosen ? Theme.accent : Theme.controlBorder
            }
        }
        contentItem: RowLayout {
            spacing: Theme.graphControlGap
            ActionButton {
                objectName: "fold-node-" + line.entry.item.id
                Layout.preferredWidth: tree.indent
                visible: line.modelData.hasChildren
                label: tree.folded[line.entry.item.id] ? "▸" : "▾"
                Accessible.name: qsTr("Replier ou déplier %1").arg(line.entry.label)
                onClicked: tree.foldRequested(line.entry.item.id)
            }
            Label {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: line.entry.label
                font.weight: line.chosen ? Font.DemiBold : Font.Normal
                color: line.chosen ? Theme.accent : Theme.textPrimary
                font.pixelSize: Theme.fontSmall
            }
        }
        ToolTip.visible: hovered && contentItem.implicitWidth > availableWidth
        ToolTip.text: entry.label
    }
}
