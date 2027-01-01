pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import SCMixer.Models
import SCMixer.Theme

// A shared native tree view for API projections, with independent disclosure
// and selection. Groups and terminal values retain their actual identities.
TreeView {
    id: view
    property var nodes: []
    property string selectedKey: ""
    property bool openRoot: false
    function openInitialRoot() {
        if (openRoot) Qt.callLater(()=>{ if (view.rows > 0) view.expand(0) })
    }
    Component.onCompleted: openInitialRoot()
    Connections {
        target: treeModel
        function onModelReset() { view.openInitialRoot() }
    }
    signal picked(var entry)
    clip: true
    model: ObjectTreeModel { id: treeModel; nodes: view.nodes }
    columnWidthProvider: () => view.width
    ScrollBar.vertical: ScrollBar {}
    delegate: Item {
        id: item
        required property int row
        required property int depth
        required property bool expanded
        required property bool hasChildren
        required property var entry
        implicitWidth: view.width
        implicitHeight: Theme.compactHeight
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Theme.space2 * item.depth
            spacing: Theme.space1
            DisclosureButton {
                Layout.preferredWidth: Theme.compactHeight
                visible: item.hasChildren
                panelOpen: item.expanded
                variant: "subtle"
                text: item.expanded ? "▾" : "▸"
                Accessible.name: item.entry.label
                onClicked: view.toggleExpanded(item.row)
            }
            ActionButton {
                id: select
                Layout.fillWidth: true
                variant: "subtle"
                text: item.entry.label
                highlighted: view.selectedKey === item.entry.key
                contentItem: Text {
                    text: select.text
                    font: select.font
                    color: select.highlighted ? Theme.accent : Theme.textPrimary
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                }
                onClicked: {
                    view.selectedKey = item.entry.key
                    view.picked(item.entry)
                }
                Keys.onRightPressed: if (item.hasChildren) view.expand(item.row)
                Keys.onLeftPressed: if (item.hasChildren) view.collapse(item.row)
            }
        }
    }
}
