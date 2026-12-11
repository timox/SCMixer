import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"
import "ApiOperations.js" as Operations
import SCMixer.Theme

Item {
    id: tab
    objectName: "api-workspace"
    property var resource: null
    property bool connected: false
    readonly property var document: resource?.document || {}
    readonly property var operations: Operations.operations(document)
    readonly property var groups: Operations.groups(operations, search.text)
    property var selectedOperation: null
    property var selectedSchema: null
    readonly property var blocks: Operations.details(document, selectedOperation)
    readonly property var firstSchema: {
        for (const section of blocks)
            for (const fact of section.rows) if (fact.schema) return fact.schema
        return null
    }
    function load() {
        if (connected && resource) { resource.dismissError(); resource.refresh() }
    }
    function methodColor(method) {
        if (method === "DELETE") return Theme.mute
        if (method === "POST") return Theme.ok
        if (method === "PUT" || method === "PATCH") return Theme.warn
        return Theme.accent
    }
    component MethodBadge: Rectangle {
        required property string method
        color: "transparent"; border.color: caption.color; radius: Theme.radiusSmall
        implicitWidth: Math.max(Theme.listRowHeight, caption.implicitWidth + Theme.graphSectionGap)
        implicitHeight: caption.implicitHeight + Theme.graphControlGap
        Label {
            id: caption; anchors.centerIn: parent
            text: parent.method; color: tab.methodColor(text); font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoSmall
        }
    }
    onGroupsChanged: {
        const rows = groups.reduce((items, group) => items.concat(group[1]), [])
        selectedOperation = rows.find(row => row.path === selectedOperation?.path && row.method === selectedOperation.method) || rows[0] || null
    }
    onSelectedOperationChanged: { selectedSchema = null; raw.expanded = false }
    onVisibleChanged: if (visible) load()
    onConnectedChanged: if (visible && connected) load()
    Component.onCompleted: if (visible) load()

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Theme.space5
        spacing: Theme.graphSectionGap
        ErrorBanner { Layout.fillWidth: true; text: tab.resource?.error || ""; onDismissed: tab.resource.dismissError() }
        Item {
            id: panes
            Layout.fillWidth: true
            Layout.fillHeight: true
            readonly property bool stacked: width < Theme.graphCompactWidth
            Rectangle {
                id: browser
                width: panes.stacked ? panes.width : Math.min(panes.width * 0.48, Theme.diagnosticApiColumn)
                height: panes.stacked ? panes.height * 0.4 : panes.height
                color: Theme.bgSurface; border.color: Theme.borderStrong; radius: Theme.radiusCard
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Theme.graphSectionGap
                    RowLayout {
                        Layout.fillWidth: true
                        Label { text: qsTr("API SCMixer"); font.weight: Font.DemiBold; color: Theme.textStrong; font.pixelSize: Theme.fontTitle }
                        Label {
                            objectName: "api-summary"
                            Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideRight
                            text: qsTr("OpenAPI %1 · %2 opérations").arg(tab.document.openapi || "").arg(tab.operations.length)
                            color: Theme.textSecondary
                        }
                        ActionButton { label: qsTr("Actualiser"); enabled: tab.connected; onClicked: tab.load() }
                    }
                    Styled.TextField {
                        id: search
                        objectName: "api-search"
                        Layout.fillWidth: true
                        placeholderText: qsTr("Filtrer méthode, route, tag ou résumé")
                        Accessible.name: placeholderText
                    }
                    ListView {
                        id: tags
                        objectName: "api-operations"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        model: tab.groups
                        ScrollBar.vertical: Styled.ScrollBar {}
                        delegate: Column {
                            id: group
                            required property var modelData
                            width: tags.width - Theme.space5
                            SectionButton {
                                id: title
                                width: group.width
                                title: qsTr("%1 · %2").arg(group.modelData[0]).arg(group.modelData[1].length)
                                expanded: true
                                onClicked: expanded = !expanded
                            }
                            Repeater {
                                model: title.expanded ? group.modelData[1] : []
                                delegate: ItemDelegate {
                                    id: row
                                    required property var modelData
                                    width: group.width
                                    height: Theme.diagnosticOperationHeight
                                    highlighted: tab.selectedOperation?.method === modelData.method && tab.selectedOperation?.path === modelData.path
                                    background: Rectangle {
                                        color: row.highlighted ? Theme.selectionZone3 : "transparent"
                                        border.color: row.visualFocus ? Theme.accent : "transparent"
                                        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: Theme.graphFrameStroke; color: Theme.borderStrong }
                                        Rectangle { visible: row.highlighted; height: parent.height; width: Theme.graphStrokeActive; color: Theme.accent }
                                    }
                                    Accessible.name: modelData.method + " " + modelData.path + " " + modelData.summary
                                    onClicked: tab.selectedOperation = modelData
                                    contentItem: RowLayout {
                                        MethodBadge { method: row.modelData.method }
                                        Label { Layout.maximumWidth: row.width * 0.60; text: row.modelData.path; elide: Text.ElideRight; font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal }
                                        Label { Layout.fillWidth: true; text: row.modelData.summary; elide: Text.ElideRight; color: Theme.textSecondary; font.pixelSize: Theme.fontSmall }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            ScrollView {
                id: detail
                x: panes.stacked ? 0 : browser.width + Theme.space5
                y: panes.stacked ? browser.height + Theme.space5 : 0
                width: Math.max(0, panes.width - x)
                height: Math.max(0, panes.height - y)
                padding: Theme.graphFramePadding
                background: Rectangle { color: Theme.bgSurface; radius: Theme.radiusCard; border.color: Theme.borderStrong }
                contentWidth: availableWidth
                clip: true
                ColumnLayout {
                    width: detail.availableWidth
                    RowLayout {
                        Layout.fillWidth: true
                        MethodBadge { visible: !!tab.selectedOperation; method: tab.selectedOperation?.method || "" }
                        Label { Layout.fillWidth: true; wrapMode: Text.Wrap; font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal; text: tab.selectedOperation?.path || qsTr("Aucune opération") }
                        ActionButton { label: qsTr("Copier la route"); enabled: !!tab.selectedOperation; onClicked: { clipboard.selectAll(); clipboard.copy() } }
                        TextEdit { id: clipboard; visible: false; readOnly: true; text: tab.selectedOperation?.path || "" }
                    }
                    Label { Layout.fillWidth: true; text: tab.selectedOperation?.summary || ""; wrapMode: Text.Wrap; font.weight: Font.DemiBold }
                    Label { Layout.fillWidth: true; text: tab.selectedOperation?.tags.join(" · ") || ""; color: Theme.textSecondary }
                    Label { Layout.fillWidth: true; text: tab.selectedOperation?.operation.description || ""; visible: !!text; wrapMode: Text.WordWrap; textFormat: Text.PlainText }
                    Repeater {
                        model: tab.blocks
                        delegate: Rectangle {
                            id: block
                            required property var modelData
                            Layout.fillWidth: true
                            implicitHeight: facts.implicitHeight + 2 * Theme.graphSectionGap
                            color: Theme.bgPanel; radius: Theme.radiusCard
                            ColumnLayout {
                                id: facts
                                anchors.centerIn: parent
                                width: parent.width - 2 * Theme.graphFramePadding
                                Label { text: block.modelData.label; font.weight: Font.DemiBold; font.capitalization: Font.AllUppercase; font.pixelSize: Theme.fontCaption; color: Theme.textSecondary }
                                Label { visible: !block.modelData.rows.length; text: block.modelData.empty; color: Theme.textSecondary }
                                Repeater {
                                    model: block.modelData.rows
                                    delegate: RowLayout {
                                        id: fact
                                        required property var modelData
                                        Layout.fillWidth: true
                                        Label { text: fact.modelData.name; font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal; Layout.maximumWidth: detail.width * 0.4; wrapMode: Text.Wrap }
                                        Label { Layout.fillWidth: true; text: fact.modelData.description; wrapMode: Text.Wrap; textFormat: Text.PlainText }
                                        Label { visible: !!text; Layout.maximumWidth: facts.width * 0.25; text: fact.modelData.mime; font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal; color: Theme.textSecondary; wrapMode: Text.Wrap }
                                        ActionButton {
                                            visible: !!fact.modelData.schema
                                            Layout.maximumWidth: facts.width * 0.35
                                            label: Operations.schemaName(fact.modelData.schema) || qsTr("Schéma")
                                            onClicked: tab.selectedSchema = fact.modelData.schema
                                        }
                                    }
                                }
                            }
                        }
                    }
                    SectionButton {
                        objectName: "api-schema"
                        visible: !!tab.firstSchema
                        Layout.fillWidth: true
                        title: qsTr("Schéma %1").arg(Operations.schemaName(tab.selectedSchema || tab.firstSchema))
                        expanded: !!tab.selectedSchema
                        onClicked: tab.selectedSchema = expanded ? null : tab.firstSchema
                    }
                    Repeater {
                        model: tab.selectedSchema ? Object.entries(Operations.resolve(tab.document, tab.selectedSchema).properties || {}) : []
                        delegate: RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            Label { text: modelData[0]; font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal; Layout.maximumWidth: detail.width * 0.4; wrapMode: Text.Wrap }
                            Label { text: Operations.schemaName(modelData[1]); color: Theme.accent }
                            Label { Layout.fillWidth: true; text: modelData[1].description || ""; wrapMode: Text.WordWrap; textFormat: Text.PlainText }
                        }
                    }
                    CodeView {
                        visible: !!tab.selectedSchema && !Operations.resolve(tab.document, tab.selectedSchema).properties
                        Layout.fillWidth: true
                        code: visible ? JSON.stringify(Operations.resolve(tab.document, tab.selectedSchema), null, 2) : ""
                    }
                    SectionButton { id: raw; visible: !!tab.selectedOperation; title: qsTr("JSON brut de l’opération"); onClicked: expanded = !expanded }
                    CodeView { Layout.fillWidth: true; visible: raw.expanded; code: visible && tab.selectedOperation ? JSON.stringify(tab.selectedOperation.operation, null, 2) : "" }
                }
            }
        }
    }
}
