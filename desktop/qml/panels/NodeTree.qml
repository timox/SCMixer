import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import "../controls"
import SCMixer.Theme

Rectangle {
    id: tree
    required property var resource
    readonly property var nodes: {
        const nodes = resource?.snapshot?.nodes || [];
        const byId = new Map(nodes.map(node => [node.nodeId, node]));
        return nodes.map(node => {
            const parents = new Set([node.nodeId]);
            let parent = byId.get(node.parentId);
            while (parent && !parents.has(parent.nodeId)) {
                parents.add(parent.nodeId);
                parent = byId.get(parent.parentId);
            }
            return {node, depth: parents.size - 1};
        });
    }

    color: Theme.bgSurface
    radius: Theme.radiusCard
    border.color: Theme.borderStrong

    Column {
        id: header
        x: 10; y: 8
        spacing: 4
        Row {
            spacing: 8
            Text { text: "ARBRE DES NŒUDS"; color: Theme.textSecondary; font.pixelSize: Theme.fontCaption; font.letterSpacing: 1 }
            Toggle { label: "Actualiser"; onToggled: tree.resource?.refresh() }
            Text { text: tree.nodes.length + " nœud(s)"; color: Theme.textSecondary; font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoSmall }
        }
    }
    ListView {
        anchors.top: header.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: 10
        clip: true
        model: tree.nodes
        ScrollBar.vertical: Styled.ScrollBar {}
        delegate: Text {
            required property var modelData
            x: modelData.depth * 14
            text: (modelData.node.kind === "group" ? "Groupe " : "") + modelData.node.nodeId
                  + (modelData.node.synthDef ? " " + modelData.node.synthDef : "")
            color: modelData.node.kind === "group" ? Theme.textSecondary : Theme.textPrimary
            font.pixelSize: Theme.fontMonoNormal
            font.family: Theme.fontMono
        }
    }
}
