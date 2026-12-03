import SCMixer.Style as Styled
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Theme
import "GraphLayout.js" as GraphLayout

ColumnLayout {
    id: panel
    required property var tree
    required property var groups
    required property string selectionKind
    required property string selectionId
    required property string status
    signal navigate(string kind, string id)
    property var folds: ({})
    readonly property var labelsByGroup: {
        const labels = new Map();
        for (const group of groups) {
            const id = String(group.groupId);
            labels.set(id, (labels.get(id) || []).concat(group.label));
        }
        return labels;
    }
    readonly property var index: GraphLayout.indexGraph(groups)
    readonly property string selectedNode: {
        if (selectionKind === "synth" || selectionKind === "group") return selectionId;
        if (selectionKind === "root") return String(tree?.rootId ?? "");
        const owner = selectionKind === "target" ? groups.find(g => g.id === selectionId) : index.byBus.get(selectionId)?.target;
        return String(owner?.groupId ?? "");
    }
    function isFolded(id) { return folds[id] ?? labelsByGroup.has(String(id)); }
    function reveal() {
        if (!tree || selectedNode === "") return;
        const parents = new Map(Array.from(tree.nodes, n => [String(n.nodeId), String(n.parentId)]));
        let id = selectedNode;
        const unfolded = Object.assign({}, folds);
        let changed = false;
        while (parents.has(id)) {
            id = parents.get(id);
            if (isFolded(id)) { unfolded[id] = false; changed = true; }
        }
        if (changed) folds = unfolded;
        const index = rows.findIndex(r => String(r.node.nodeId) === selectedNode);
        if (index >= 0) list.positionViewAtIndex(index, ListView.Contain);
    }
    Timer { id: revealTimer; interval: 0; onTriggered: panel.reveal() }
    onSelectedNodeChanged: revealTimer.restart()
    onTreeChanged: { if (!tree) folds = ({}); else revealTimer.restart(); }
    onLabelsByGroupChanged: revealTimer.restart()
    readonly property var rows: {
        if (!tree) return [];
        const children = new Map();
        for (const n of tree.nodes) {
            if (!children.has(n.parentId)) children.set(n.parentId, []);
            children.get(n.parentId).push(n);
        }
        const result = [];
        function walk(node, depth) {
            const kids = children.get(node.nodeId) || [];
            result.push({ node, depth, expandable: kids.length > 0 });
            if (!panel.isFolded(node.nodeId)) kids.forEach(child => walk(child, depth + 1));
        }
        walk({ nodeId: tree.rootId, kind: "group" }, 0);
        return result;
    }

    Label {
        Layout.fillWidth: true
        text: qsTr("Arbre SuperCollider")
        elide: Text.ElideRight
        color: Theme.title
        font.pixelSize: Theme.fontTitle
    }
    Label {
        Layout.fillWidth: true
        visible: !panel.tree
        text: panel.status || qsTr("Lecture de l’arbre…")
        wrapMode: Text.Wrap
        color: Theme.dim
    }
    ListView {
        id: list
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        model: panel.rows
        ScrollBar.vertical: Styled.ScrollBar {}
        delegate: ItemDelegate {
            id: row
            required property var modelData
            readonly property var node: modelData.node
            readonly property string key: String(node.nodeId)
            readonly property bool group: node.kind === "group"
            readonly property var entry: panel.index.byNode.get(key)?.node
            readonly property string label: {
                if (key === String(panel.tree?.rootId)) return qsTr("Serveur SC");
                if (!group) return entry?.label || node.synthDef || qsTr("Synth #%1").arg(key);
                const owners = panel.labelsByGroup.get(key) || [];
                return qsTr("Groupe #%1").arg(key) + (owners.length ? " · " + owners.join(" / ") : "");
            }
            width: list.width
            height: 32
            leftPadding: 2 + modelData.depth * 10
            rightPadding: 6
            objectName: "sc-tree-node-" + key
            highlighted: key === panel.selectedNode
            Accessible.name: label
            Accessible.selected: highlighted
            onClicked: panel.navigate(key === String(panel.tree.rootId) ? "root" : node.kind, key)
            background: Rectangle {
                radius: Theme.radiusMd
                color: row.highlighted || row.hovered ? Theme.panel2 : "transparent"
                border.color: row.highlighted || row.visualFocus ? Theme.accent : "transparent"
            }
            contentItem: RowLayout {
                spacing: 4
                ToolButton {
                    objectName: "fold-node-" + row.key
                    Layout.preferredWidth: 22
                    Layout.preferredHeight: 26
                    visible: row.modelData.expandable
                    text: panel.isFolded(row.key) ? "▸" : "▾"
                    Accessible.name: (panel.isFolded(row.key) ? qsTr("Déplier %1") : qsTr("Replier %1")).arg(row.label)
                    onClicked: panel.folds = Object.assign({}, panel.folds, { [row.key]: !panel.isFolded(row.key) })
                }
                GraphBadge {
                    glyphRole: row.group ? "group" : GraphLayout.nodeRole(row.entry || row.node)
                }
                Label {
                    Layout.fillWidth: true
                    text: row.label
                    color: row.group ? Theme.title : Theme.text
                    elide: Text.ElideRight
                }
            }
            Styled.ToolTip.visible: hovered && label.length > 0
            Styled.ToolTip.text: group ? label : label + " · " + node.synthDef + " · #" + key
        }
    }
}
