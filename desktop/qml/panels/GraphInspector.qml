import "../dsp"
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Theme
import "../controls"
import "../controls/Contract.js" as Contract
import "GraphNavigation.js" as Nav

ScrollView {
    id: inspector
    required property var modelIndex
    required property var snapshot
    required property string selectedId
    required property var trail
    required property var store
    required property var dspLibrary
    signal picked(string id)
    signal settingsRequested(var link)
    signal treeRequested()
    readonly property var entry: modelIndex.byId.get(selectedId)
    readonly property var record: entry?.item || ({})
    readonly property bool isNode: entry?.category === "node"
    readonly property bool isBus: entry?.category === "bus"
    readonly property string busSummary: record.readers && record.writers ? qsTr("%1 · %2 · %3")
        .arg(record.width === 2 ? qsTr("Stéréo") : record.width === 1 ? qsTr("1 canal") : qsTr("%1 canaux").arg(record.width))
        .arg(record.writers.length === 1 ? qsTr("1 écrivain") : qsTr("%1 écrivains").arg(record.writers.length))
        .arg(record.readers.length === 1 ? qsTr("1 lecteur") : qsTr("%1 lecteurs").arg(record.readers.length)) : ""
    readonly property var settingsLinks: {
        const records = record.readers ? record.readers.map(id => modelIndex.byId.get(id)) : [entry]
        return records.filter(e => e?.item.hints?.settingsLink).map(e => ({id:e.item.id,label:e.label, link:e.item.hints.settingsLink}))
    }
    readonly property var parentGroup: modelIndex.byId.get(record.parent)?.item
    property var sheetLink: null
    property var spectrumResource: null

    function links(ids, numbered) {
        const rows = (ids || []).map(id => {
            const item = modelIndex.byId.get(id)
            return {id, label:item?.label || id, parent:modelIndex.byId.get(item?.item.parent), nodeId:item?.item.nodeId}
        })
        const counts = labels => {
            const seen = new Map()
            for (const label of labels) seen.set(label, (seen.get(label) || 0) + 1)
            return seen
        }
        const names = counts(rows.map(row => row.label))
        for (const row of rows)
            if (names.get(row.label) > 1 && row.parent) row.label += " · " + (row.parent.item.hints?.label || row.parent.label)
        const qualified = counts(rows.map(row => row.label))
        return rows.map((row, i) => ({id:row.id, label:(numbered ? (i + 1) + ". " : "") + row.label
            + (qualified.get(row.label) > 1 ? " #" + row.nodeId : "")}))
    }
    function endpoints(ids, writer) {
        const rows = links(ids, false)
        const ownerCounts = new Map()
        for (const row of rows) {
            const parent = modelIndex.byId.get(row.id)?.item.parent
            ownerCounts.set(parent, (ownerCounts.get(parent) || 0) + 1)
        }
        return rows.map((row, i) => {
            const node = modelIndex.byId.get(row.id), group = modelIndex.byId.get(node?.item.parent)
            const owner = group?.item.hints?.label
            const label = writer && owner && ownerCounts.get(group.item.id) === 1 ? owner : row.label
            const details = []
            if (group) {
                details.push(qsTr("Groupe #%1").arg(group.item.nodeId))
                const rank = group.item.children.indexOf(row.id)
                if (rank >= 0) details.push(qsTr("rang %1/%2").arg(rank + 1).arg(group.item.children.length))
            }
            if (!writer && node?.item.writes?.length)
                details.push(qsTr("écrit %1").arg(node.item.writes.map(Nav.channelRange).join(", ")))
            return {id:row.id, label:(i + 1) + ". " + label, detail:details.join(" · ")}
        })
    }
    function portLinks(ports) {
        const buses = snapshot.buses || []
        const rows = new Map()
        for (const port of ports || []) {
            const matches = buses.filter(bus => bus.first >= port.first && bus.first + bus.width <= port.first + port.width)
            for (const bus of matches) rows.set(bus.id, {id:bus.id, label:qsTr("Bus %1").arg(Nav.range(bus))})
            if (!matches.length) rows.set(Nav.range(port), {label:qsTr("Bus %1 · non localisé").arg(Nav.range(port))})
        }
        return Array.from(rows.values())
    }
    readonly property var sections: {
        if (isNode) return [{label:qsTr("Bus lus"), rows:portLinks(record.reads)}, {label:qsTr("Bus écrits"), rows:portLinks(record.writes)}]
        if (isBus) return [
            {label:qsTr("Écrit par · ordre d’exécution"), rows:endpoints(record.writers, true)},
            {label:qsTr("Lu par"), rows:endpoints(record.readers, false)}]
        return entry ? [{label:qsTr("Enfants dans l’ordre d’exécution · %1 nœud(s)").arg(
            (snapshot.nodes || []).filter(n => Nav.ancestry(modelIndex,n.id).some(e => e === entry)).length),
            rows:links(record.children,true)}] : []
    }
    readonly property var orphans: (snapshot.orphans || []).filter(o =>
        entry?.category === "server" || trail.length && (Nav.ancestry(modelIndex, o.node).includes(entry)
        || (entry.category === "bus" && [...record.readers, ...record.writers].includes(o.node))))
    clip: true
    contentWidth: availableWidth
    padding: Theme.graphSectionGap
    ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
    background: Rectangle { color: Theme.bgSurface; border.color: Theme.controlBorder; radius: Theme.radiusCard }
    component Caption: Label {
        Layout.fillWidth: true
        color: Theme.textSecondary
        wrapMode: Text.Wrap
        font.pixelSize: Theme.fontCaption
    }
    component Link: ActionButton {
        Layout.fillWidth: true
        flat: true
        background: Rectangle { color: parent.hovered ? Theme.bgRaised : "transparent"; border.color: parent.visualFocus ? Theme.focusRing : "transparent" }
        contentItem: Label { text: parent.text; color: Theme.accent; font.pixelSize: Theme.fontSmall; verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight }
    }
    ColumnLayout {
        width: inspector.availableWidth
        spacing: Theme.graphSectionGap
        RowLayout {
            Layout.fillWidth: true
            visible: !!inspector.entry
            GraphBadge { kind: inspector.entry?.kind || ""; size: Theme.graphBadgeSizeLarge }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.graphControlGap
                Label {
                    objectName: "graph-inspector-title"
                    Layout.fillWidth: true
                    text: inspector.isBus ? qsTr("Bus %1").arg(Nav.channelRange(inspector.record)) : inspector.entry?.label || ""
                    wrapMode: Text.Wrap
                    color: Theme.textStrong
                    font.pixelSize: Theme.fontTitle
                }
                Caption {
                    visible: inspector.isNode || inspector.isBus
                    text: inspector.isBus ? inspector.busSummary : inspector.isNode ? qsTr("Nœud #%1 · %2 · %3").arg(inspector.record.nodeId)
                        .arg(inspector.record.synthDef).arg(Theme.graphBadgeKinds[Theme.graphBadgeKind(inspector.entry.kind)].label)
                        + (inspector.record.hints?.processingActive === true ? qsTr(" · Actif")
                           : inspector.record.hints?.processingActive === false ? qsTr(" · Contourné") : "") : ""
                    wrapMode: Text.Wrap
                }
            }
        }
        StageSpectrumProbe {
            Layout.fillWidth: true
            visible: inspector.isNode && inspector.record.reads?.length > 0 && inspector.record.writes?.length > 0
            node: inspector.record
            revision: inspector.snapshot.revision || ""
            resource: inspector.spectrumResource
        }
        Caption { visible: !!inspector.entry && !inspector.isBus; text: qsTr("Position dans SuperCollider") }
        Label {
            Layout.fillWidth: true
            visible: !!inspector.entry && !inspector.isBus
            padding: Theme.graphSectionGap
            background: Rectangle { color: Theme.selectionZone3; radius: Theme.radiusSmall }
            color: Theme.textPrimary
            font.pixelSize: Theme.fontSmall
            wrapMode: Text.Wrap
            text: inspector.trail.filter(e => e.category === "group" || e.category === "server").map(e => e.label).join(" › ")
                  + (inspector.parentGroup ? "\n" + qsTr("Rang %1 sur %2 dans son groupe")
                  .arg(inspector.parentGroup.children.indexOf(inspector.selectedId) + 1).arg(inspector.parentGroup.children.length) : "")
        }
        Repeater {
            model: inspector.record.hints?.inputs || []
            delegate: Label {
                required property var modelData
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                readonly property bool repeated: (modelData.sameNameAs || []).length > 0
                color: repeated ? Theme.warn : Theme.textSecondary
                text: modelData.label + " · " + Contract.inputRange(modelData) + " · " + modelData.id
                      + (repeated ? qsTr(" · nom en double") : "")
                HoverHandler { id: inputHover }
                ToolTip.visible: inputHover.hovered
                ToolTip.text: [modelData.id, ...(modelData.sameNameAs || [])].join("\n")
            }
        }
        Repeater {
            model: inspector.sections
            delegate: ColumnLayout {
                id: section
                required property var modelData
                Layout.fillWidth: true
                spacing: Theme.graphControlGap
                Caption { objectName: "graph-section-" + section.modelData.label; text: section.modelData.label }
                Caption { visible: !section.modelData.rows.length; text: qsTr("Aucun") }
                Repeater {
                    model: section.modelData.rows
                    delegate: Link {
                        required property var modelData
                        text: modelData.label
                        id: endpoint
                        objectName: "graph-" + section.modelData.label + "-" + (modelData.id || "")
                        implicitHeight: Math.max(Theme.graphNodeHeight, contentItem.implicitHeight)
                        contentItem: ColumnLayout {
                            spacing: 0
                            Label {
                                Layout.fillWidth: true
                                text: endpoint.text
                                font.family: inspector.isNode ? Theme.fontMono : Theme.fontSans
                                font.pixelSize: inspector.isNode ? Theme.fontMonoNormal : Theme.fontSmall
                                elide: Text.ElideRight
                                color: Theme.textPrimary
                            }
                            Caption {
                                visible: !!endpoint.modelData.detail
                                text: endpoint.modelData.detail || ""
                            }
                        }
                        enabled: !!modelData.id
                        onClicked: inspector.picked(modelData.id)
                    }
                }
            }
        }
        GraphToolbox { Layout.fillWidth: true; visible: inspector.isNode }
        Caption { visible: inspector.orphans.length > 0; text: qsTr("Liaisons non rapprochées"); color: Theme.warn }
        Repeater {
            model: inspector.orphans
            delegate: Caption {
                required property var modelData
                objectName: "orphan-" + modelData.node
                text: (inspector.modelIndex.byId.get(modelData.node)?.label || modelData.node) + " · " + modelData.reason
                color: Theme.warn
            }
        }
        Caption { visible: !!inspector.entry; text: qsTr("Aller à") }
        Repeater {
            model: inspector.settingsLinks
            delegate: Link {
                required property var modelData
                objectName: "graph-settings-" + modelData.id
                text: qsTr("Réglages · %1").arg(modelData.label)
                onClicked: inspector.settingsRequested(modelData.link)
            }
        }
        Repeater {
            model: inspector.record.hints?.sheets || []
            delegate: Link {
                required property var modelData
                objectName: "graph-sheet-" + modelData.stage
                text: qsTr("Fiche DSP · %1").arg(inspector.store?.parameters?.[modelData.scope]?.[modelData.stage]?.label || modelData.stage)
                onClicked: {
                    if (sheet.popup?.visible) sheet.popup.close()
                    inspector.sheetLink = modelData
                    sheet.openDspSheet(false)
                }
            }
        }
        DspSheetButton {
            id: sheet
            visible: false
            readonly property var target: inspector.sheetLink
            readonly property var sources: inspector.store?.sources
            readonly property int row: target && sources ? sources.indexOf(target.target) : -1
            readonly property var state: row >= 0 ? sources.get(row) : inspector.store?.[target?.target || ""]
            descriptors: inspector.store?.parameters?.[target?.scope || ""]?.[target?.stage || ""] || ({})
            dspLibrary: inspector.dspLibrary
            stage: target?.stage || ""
            dspTarget: ({scope:target?.scope || "", targetId:target?.target || ""})
            graphName: inspector.record.synthDef || ""
            openOnGraph: true
            context: ({width:state?.width, targetLabel:state?.name || target?.target || ""})
            value: (state?.processing || state)?.[stage] || ({})
            appliedVariant: state?.variants?.[stage] || null
        }
        Link {
            visible: !!inspector.entry
            text: qsTr("Dans l’arbre SC")
            onClicked: inspector.treeRequested()
        }
    }
}
