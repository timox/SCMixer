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
    model: rows
    clip: true
    reuseItems: true
    ScrollBar.vertical: ScrollBar {}
    function reveal(id) {
        const pos = rows.findIndex(row => row.entry.item.id === id)
        if (pos >= 0) positionViewAtIndex(pos, ListView.Contain)
    }
    delegate: ItemDelegate {
        id: line
        required property var modelData
        implicitWidth: tree.width
        width: tree.width
        height: Math.max(implicitHeight, Theme.graphNodeHeight)
        readonly property var entry: modelData.entry
        objectName: "sc-tree-node-" + entry.item.id
        leftPadding: Theme.graphControlGap + Math.min(tree.width / 3, modelData.depth * Theme.graphSectionGap)
        Accessible.name: entry.label
        Accessible.selected: tree.trail[tree.trail.length - 1] === entry
        onClicked: tree.picked(entry.item.id)
        background: Rectangle {
            color: Nav.zone(line.entry, tree.trail, Theme)
            border.color: line.visualFocus ? Theme.focusRing : "transparent"
            radius: Theme.radiusSm
        }
        contentItem: RowLayout {
            spacing: Theme.graphControlGap
            ActionButton {
                objectName: "fold-node-" + line.entry.item.id
                visible: !!line.entry.item.children?.length
                label: tree.folded[line.entry.item.id] ? "▸" : "▾"
                Accessible.name: qsTr("Replier ou déplier %1").arg(line.entry.label)
                onClicked: tree.foldRequested(line.entry.item.id)
            }
            Label {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: line.entry.label
                color: Theme.textPrimary
                font.pixelSize: Theme.fontSmall
            }
        }
        ToolTip.visible: hovered && contentItem.implicitWidth > availableWidth
        ToolTip.text: entry.label
    }
}
