pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"
import "../controls/Theme.js" as Theme
import "GraphSheets.js" as Sheets
import "GraphLayout.js" as LayoutData

ScrollView {
    id: inspector
    required property var groups
    required property var links
    required property var tree
    required property var client
    required property var store
    required property string selectionKind
    required property string selectionId
    signal navigate(string kind, string id)

    readonly property var catalog: store?.parameters || ({})
    readonly property var index: LayoutData.indexGraph(groups)
    readonly property var nodeEntry: selectionKind === "synth" ? index.byNode.get(selectionId) : null
    readonly property var busEntry: selectionKind === "bus" ? index.byBus.get(selectionId) : null
    readonly property var target: nodeEntry?.target || busEntry?.target ||
        (selectionKind === "target" ? groups.find(g => g.id === selectionId) : null)
    readonly property var serverNode: tree?.nodes?.find(n => String(n.nodeId) === selectionId)
    readonly property string synthDef: selectionKind === "synth" ? (nodeEntry?.node.synthDef || serverNode?.synthDef || "") : ""
    readonly property bool output: target?.id === "master" || target?.id === "cue"
    readonly property var settings: {
        if (!target || !store) return null;
        if (output) return target.id === "master" ? store.master : store.cue;
        const row = store.sources?.indexOf(target.id) ?? -1;
        return row < 0 ? null : store.sources.get(row);
    }
    readonly property int channels: {
        if (output) return 2;
        if (settings?.width || nodeEntry?.lane.width) return settings?.width || nodeEntry.lane.width;
        // The catalog verifies the full {width} pattern before linking the sheet for an unclaimed node.
        const match = /_(\d+)$/.exec(synthDef);
        return match ? Number(match[1]) : 0;
    }
    readonly property var sheets: {
        if (!synthDef) return [];
        const entries = Sheets.matchingSheets(catalog, output ? "output" : "source", synthDef, channels, settings?.variants);
        return entries.length ? entries : [{ descriptor: {label: synthDef, implementation: {name: synthDef, synthDef}}, path: synthDef, internal: true, model: "", variant: null }];
    }
    property string sheetPath: ""
    readonly property var chosenSheet: sheets.find(s => s.path === sheetPath)
    function openSheet(path) {
        if (sheet.popup?.visible) sheet.popup.close();
        sheetPath = path;
        sheet.openSheet();
    }
    readonly property var related: {
        if (selectionKind === "root" || selectionKind === "group") {
            const parent = selectionKind === "root" ? tree?.rootId : selectionId;
            return (tree?.nodes || []).filter(n => String(n.parentId) === String(parent)).map(n =>
                ({ kind: n.kind, id:String(n.nodeId), label:n.kind === "group" ? groupLabel(n.nodeId) : nodeLabel(n.nodeId) }));
        }
        if (selectionKind === "target")
            return (target?.lanes || []).map(l => ({ kind:"bus", id:String(l.id), label:l.label }));
        if (selectionKind === "bus") {
            const routes = links.filter(e => String(e.busId) === selectionId);
            const writers = new Set(routes.map(e => String(e.from))), readers = new Set(routes.map(e => String(e.to)));
            return [...Array.from(writers, id => ({kind:"synth", id, label:qsTr("Écrit · %1").arg(nodeLabel(id))})),
                    ...Array.from(readers, id => ({kind:"synth", id, label:qsTr("Lit · %1").arg(nodeLabel(id))}))];
        }
        return links.filter(e => String(e.from) === selectionId || String(e.to) === selectionId).map(e => {
            const receives = String(e.to) === selectionId;
            return {kind:"bus", id:String(e.busId), label: (receives ? qsTr("Reçoit de %1 · bus %2") : qsTr("Envoie à %1 · bus %2"))
                        .arg(nodeLabel(receives ? e.from : e.to)).arg(e.busId)};
        });
    }

    function groupLabel(id) {
        const names = groups.filter(g => String(g.groupId) === String(id)).map(g => g.label);
        return qsTr("Groupe #%1").arg(id) + (names.length ? " · " + names.join(" / ") : "");
    }
    function nodeLabel(id) {
        const entry = index.byNode.get(String(id));
        if (entry) return entry.target.label + " · " + entry.node.label;
        const n = tree?.nodes?.find(v => String(v.nodeId) === String(id));
        return (n?.synthDef || qsTr("Synth")) + " #" + id;
    }

    clip: true
    contentWidth: availableWidth
    ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
    ColumnLayout {
        width: inspector.availableWidth
        spacing: 8
        Label { text: qsTr("Inspecteur"); color: Theme.title; font.pixelSize: Theme.fontPanelTitle }
        RowLayout {
            Layout.fillWidth: true
            GraphBadge {
                glyphRole: inspector.selectionKind === "synth" ? LayoutData.nodeRole(inspector.nodeEntry?.node || {})
                    : inspector.selectionKind === "target" ? (inspector.output ? "output" : "source")
                    : inspector.selectionKind === "bus" ? "bus" : "group"
            }
            Label {
                objectName: "graph-inspector-title"
                Layout.fillWidth: true
                color: Theme.title
                font.bold: true
                wrapMode: Text.Wrap
                text: inspector.selectionKind === "synth" ? inspector.nodeLabel(inspector.selectionId)
                    : inspector.selectionKind === "group" ? inspector.groupLabel(inspector.selectionId)
                    : inspector.selectionKind === "bus" ? inspector.busEntry?.lane.label || qsTr("Bus %1").arg(inspector.selectionId)
                    : inspector.target?.label || qsTr("Session")
            }
        }
        Label {
            visible: !!inspector.synthDef
            Layout.fillWidth: true
            text: inspector.synthDef + " · #" + inspector.selectionId
            color: Theme.dim
            wrapMode: Text.WrapAnywhere
        }
        Label { visible: inspector.sheets.length > 0; text: qsTr("Fiches DSP"); color: Theme.dim }
        Repeater {
            model: inspector.sheets
            delegate: ItemDelegate {
                required property var modelData
                objectName: "graph-sheet-" + modelData.path
                Layout.fillWidth: true
                text: modelData.variant?.name || modelData.descriptor.label
                Accessible.name: qsTr("Fiche DSP et graphe · %1").arg(text)
                contentItem: Label { text: parent.text; wrapMode: Text.Wrap; color: Theme.accent }
                onClicked: inspector.openSheet(modelData.path)
            }
        }
        DspImplementation {
            id: sheet
            visible: false
            descriptors: inspector.chosenSheet?.descriptor || ({})
            appliedVariant: inspector.chosenSheet?.variant || null
            value: ({ model: inspector.chosenSheet?.model || "" })
            graphName: inspector.synthDef
            openOnGraph: true
            context: ({width: inspector.channels, targetLabel: inspector.target?.label || ""})
            noteScope: inspector.chosenSheet?.internal || !inspector.target ? "/synthdefs/" + inspector.sheetPath
                : (inspector.output ? "/api/outputs/" : "/api/sources/") + inspector.target.id
                    + (inspector.output ? "/" : "/processing/") + inspector.sheetPath
            client: inspector.client
            apiBase: inspector.client?.baseUrl || ""
        }
        Label {
            Layout.fillWidth: true
            color: Theme.dim
            text: inspector.selectionKind === "bus" || inspector.selectionKind === "synth" ? qsTr("Liaisons audio")
                : inspector.selectionKind === "target" ? qsTr("Bus audio") : qsTr("Ordre d’exécution")
        }
        Repeater {
            model: inspector.related
            delegate: ItemDelegate {
                required property var modelData
                Layout.fillWidth: true
                text: modelData.label
                Accessible.name: text
                contentItem: Label { text: parent.text; wrapMode: Text.Wrap; color: Theme.text }
                onClicked: inspector.navigate(modelData.kind, modelData.id)
            }
        }
        Label {
            visible: inspector.related.length === 0
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            color: Theme.dim
            text: qsTr("Aucun élément décrit pour cette sélection.")
        }
    }
}
