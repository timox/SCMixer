import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Theme
import SCMixer.Style as Styled
import "CompiledGraphLayout.js" as Graph

ColumnLayout {
    id: graph
    required property var library
    required property string synthDef
    property string stageName: ""
    property var stageLabels: ({})
    property string scope: ""
    property string engineStatus: ""
    property var startAction: null
    property var availableRanges: []
    signal helpRequested(string className)
    signal codeRequested(var location)
    readonly property var resource: library?.graph(synthDef, graph) || null
    readonly property var document: resource?.document?.synthDef === synthDef ? resource.document : null
    readonly property var nodes: document?.nodes || []
    readonly property var stage: document?.stages?.find(s => s.stage === stageName && (!scope || s.scope === scope)) || null
    readonly property bool canFocus: Graph.hasMembers(stage)
    property bool stageRequested: true
    readonly property bool stageOnly: stageRequested && canFocus
    property int selectedId: -1
    readonly property var selected: diagram.plan.nodes.find(node => node.id === selectedId) || null
    readonly property var sourceRange: selected?.raw.sourceRange || null
    readonly property bool stopped: engineStatus === "stopped" || engineStatus === "failed"
    readonly property string status: stopped ? qsTr("Le graphe des UGens compilés s’affiche quand le moteur tourne.")
        : !synthDef ? qsTr("Nom de SynthDef indisponible.")
        : resource?.error || (resource?.loading ? qsTr("Lecture de la définition compilée…")
        : !nodes.length ? qsTr("Aucun UGen compilé disponible.") : "")
    function choose(id) {
        selectedId = id
        diagram.reveal(id)
    }
    function selectInitial() {
        const node = diagram.plan.nodes.find(n => n.inStage && !n.controls.length) || diagram.plan.nodes[0]
        if (!diagram.plan.nodes.some(n => n.id === selectedId)) selectedId = node?.id ?? -1
    }
    function describe(node) {
        if (!node) return ""
        const args = node.inputs.map(input => {
            if (input.node === undefined) return String(input.value)
            const origin = nodes.find(n => n.id === input.node)
            return (input.argument ? input.argument + " ← " : "") + (origin ? Graph.nodeLabel(origin) : input.node) + "[" + input.output + "]"
        })
        const outputs = nodes.filter(n => n.inputs?.some(input => input.node === node.id)).map(Graph.nodeLabel)
        const controls = node.controls.map(c => [c.name + " : " + c.default, c.setting?.field].filter(Boolean).join(" · "))
        return [node.label + " (" + node.rate + ")", controls.join(", "),
                args.length ? qsTr("Entrées : %1").arg(args.join(", ")) : "",
                outputs.length ? qsTr("Sortie vers %1").arg(outputs.join(", ")) : ""].filter(Boolean).join(" · ")
    }
    onResourceChanged: if (resource && !stopped) Qt.callLater(load)
    onStoppedChanged: if (!stopped) Qt.callLater(load)
    function load() { if (!stopped) resource?.refresh() }
    onDocumentChanged: { selectedId = -1; stageRequested = true }
    Flow {
        visible: graph.nodes.length > 0 && !graph.stopped
        Layout.fillWidth: true
        spacing: Theme.graphControlGap
        ActionButton {
            objectName: "ugen-stage"; label: qsTr("Étage")
            checked: graph.stageOnly; enabled: graph.canFocus
            onClicked: graph.stageRequested = true
        }
        ActionButton {
            objectName: "ugen-entire"; label: qsTr("SynthDef entière")
            checked: !graph.stageOnly
            onClicked: graph.stageRequested = false
        }
        ActionButton {
            label: "−"
            Accessible.name: qsTr("Réduire le graphe")
            enabled: diagram.zoom > Theme.graphZoomMin
            onClicked: diagram.zoomAt(diagram.zoom / 1.2, diagram.width / 2, diagram.height / 2)
        }
        ActionButton {
            label: "+"
            Accessible.name: qsTr("Agrandir le graphe")
            enabled: diagram.zoom < Theme.graphZoomMax
            onClicked: diagram.zoomAt(diagram.zoom * 1.2, diagram.width / 2, diagram.height / 2)
        }
        Repeater {
            model: diagram.visibleRates
            delegate: Label {
                required property string modelData
                text: ({ar:"━ ar", kr:"╌ kr", ir:"· ir", dr:"┄ dr"})[modelData] || modelData
                color: diagram.ink(modelData); font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal
                height: Theme.listGroupHeight; verticalAlignment: Text.AlignVCenter
            }
        }
        Label {
            visible: diagram.plan.nodes.some(n => n.controls.length)
            text: qsTr("⏢ contrôle"); color: Theme.controlBorder; height: Theme.listGroupHeight; verticalAlignment: Text.AlignVCenter
        }
        Label {
            text: qsTr("Ordre de dumpUGens · %1 UGens sur %2").arg(diagram.plan.nodes.length).arg(graph.nodes.length)
            color: Theme.textSecondary; height: Theme.listGroupHeight; verticalAlignment: Text.AlignVCenter
        }
    }
    Label {
        objectName: "ugen-status"
        Layout.fillWidth: true
        text: graph.status || (!graph.canFocus && graph.stageName ? qsTr("Le moteur ne publie pas les UGens de cet étage séparément.") : "")
        visible: text !== ""; color: Theme.textSecondary; wrapMode: Text.Wrap
    }
    ActionButton {
        visible: graph.stopped && !!graph.startAction?.enabled
        label: qsTr("Démarrer le moteur")
        onClicked: graph.startAction.trigger()
    }
    ActionButton {
        visible: !graph.stopped && !!graph.resource?.error
        label: qsTr("Réessayer"); onClicked: graph.load()
    }
    CompiledGraphMap {
        id: diagram
        objectName: "ugen-map"
        visible: graph.nodes.length > 0 && !graph.stopped
        Layout.fillWidth: true; Layout.fillHeight: true
        document: graph.document; stage: graph.stage; stageOnly: graph.stageOnly
        stageLabels: graph.stageLabels
        selectedId: graph.selectedId
        onPicked: id => graph.selectedId = id
        onPlanChanged: Qt.callLater(graph.selectInitial)
    }
    Flow {
        visible: diagram.visible
        Layout.fillWidth: true; spacing: Theme.graphSectionGap
        Styled.ComboBox {
            id: picker
            objectName: "ugen-picker"
            width: Math.min(graph.width, Theme.graphGroupTitleWidth)
            model: diagram.plan.nodes; textRole: "label"
            currentIndex: model.findIndex(n => n.id === graph.selectedId)
            Accessible.name: qsTr("UGen à inspecter")
            onActivated: index => graph.choose(model[index].id)
        }
        ActionButton {
            objectName: "ugen-open-code"
            visible: !!graph.sourceRange && graph.availableRanges.some(r => r.file === graph.sourceRange.file
                     && r.from <= graph.sourceRange.from && r.to >= graph.sourceRange.to)
            label: qsTr("Voir la ligne %1 du code").arg(graph.sourceRange?.from || "")
            onClicked: graph.codeRequested(graph.sourceRange)
        }
        ActionButton {
            objectName: "ugen-open-help"
            visible: !!graph.selected?.raw.className && !!graph.library?.help
            label: qsTr("Aide %1").arg(graph.selected?.raw.className || "")
            onClicked: graph.helpRequested(graph.selected.raw.className)
        }
    }
    Label {
        visible: diagram.visible && !!graph.selected
        Layout.fillWidth: true; maximumLineCount: 3; elide: Text.ElideRight; wrapMode: Text.Wrap
        text: graph.describe(graph.selected); color: Theme.textPrimary; font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal
        ToolTip.visible: detailsHover.hovered; ToolTip.text: text; HoverHandler {id: detailsHover}
    }
    Item { visible: !diagram.visible; Layout.fillHeight: true }
}
