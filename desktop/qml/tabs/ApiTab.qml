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
    function load() {
        if (connected && resource) { resource.dismissError(); resource.refresh() }
    }
    function methodColor(method) {
        if (method === "DELETE") return Theme.stateDanger
        if (method === "POST") return Theme.stateOk
        if (method === "PUT" || method === "PATCH") return Theme.stateWarn
        return Theme.accent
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
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.space5
            ColumnLayout {
                Layout.preferredWidth: Math.min(tab.width * 0.48, Theme.cellWidth * 5)
                Layout.minimumWidth: 0
                Layout.fillHeight: true
                RowLayout {
                    Layout.fillWidth: true
                    Label { text: qsTr("API SCMixer"); font.bold: true; color: Theme.textTitle; Layout.fillWidth: true }
                    ActionButton { label: qsTr("Actualiser"); enabled: tab.connected; onClicked: tab.load() }
                }
                Label {
                    objectName: "api-summary"
                    text: qsTr("OpenAPI %1 · %2 opérations").arg(tab.document.openapi || "").arg(tab.operations.length)
                    color: Theme.textSecondary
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
                                height: Theme.listGroupHeight
                                highlighted: tab.selectedOperation?.method === modelData.method && tab.selectedOperation?.path === modelData.path
                                background: Rectangle {
                                    color: row.highlighted ? Theme.panel2 : "transparent"
                                    border.color: row.highlighted || row.visualFocus ? Theme.accent : "transparent"
                                    radius: Theme.radiusSm
                                }
                                Accessible.name: modelData.method + " " + modelData.path + " " + modelData.summary
                                onClicked: tab.selectedOperation = modelData
                                contentItem: RowLayout {
                                    Rectangle {
                                        color: "transparent"; border.color: badge.color; radius: Theme.radiusSm
                                        implicitWidth: badge.implicitWidth + Theme.space5
                                        implicitHeight: badge.implicitHeight + Theme.graphControlGap
                                        Label { id: badge; anchors.centerIn: parent; text: row.modelData.method; color: tab.methodColor(text); font.family: Theme.fontMono; font.pixelSize: Theme.fontSmall }
                                    }
                                    Label { Layout.maximumWidth: row.width * 0.60; text: row.modelData.path; elide: Text.ElideRight; font.family: Theme.fontMono; font.pixelSize: Theme.fontSmall }
                                    Label { Layout.fillWidth: true; text: row.modelData.summary; elide: Text.ElideRight; color: Theme.textSecondary; font.pixelSize: Theme.fontSmall }
                                }
                            }
                        }
                    }
                }
            }
            ScrollView {
                id: detail
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentWidth: availableWidth
                clip: true
                ColumnLayout {
                    width: detail.availableWidth
                    RowLayout {
                        Layout.fillWidth: true
                        Label { Layout.fillWidth: true; wrapMode: Text.Wrap; font.family: Theme.fontMono; text: tab.selectedOperation ? tab.selectedOperation.method + " " + tab.selectedOperation.path : qsTr("Aucune opération") }
                        ActionButton { label: qsTr("Copier la route"); enabled: !!tab.selectedOperation; onClicked: { clipboard.selectAll(); clipboard.copy() } }
                        TextEdit { id: clipboard; visible: false; readOnly: true; text: tab.selectedOperation?.path || "" }
                    }
                    Label { Layout.fillWidth: true; text: tab.selectedOperation?.summary || ""; wrapMode: Text.Wrap; font.bold: true }
                    Label { Layout.fillWidth: true; text: tab.selectedOperation?.tags.join(" · ") || ""; color: Theme.textSecondary }
                    Label { Layout.fillWidth: true; text: tab.selectedOperation?.operation.description || ""; visible: !!text; wrapMode: Text.WordWrap; textFormat: Text.PlainText }
                    Repeater {
                        model: tab.blocks
                        delegate: ColumnLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            Label { text: modelData.label; font.bold: true }
                            Repeater {
                                model: modelData.rows
                                delegate: RowLayout {
                                    id: fact
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Label { text: fact.modelData.name; font.family: Theme.fontMono; Layout.maximumWidth: detail.width * 0.4; wrapMode: Text.Wrap }
                                    Label { Layout.fillWidth: true; text: fact.modelData.description; wrapMode: Text.WordWrap; textFormat: Text.PlainText }
                                    ActionButton { visible: !!fact.modelData.schema; label: qsTr("Schéma"); onClicked: tab.selectedSchema = fact.modelData.schema }
                                }
                            }
                        }
                    }
                    Label { visible: !!tab.selectedSchema; text: qsTr("Schéma %1").arg(Operations.schemaName(tab.selectedSchema)); font.bold: true }
                    Repeater {
                        model: tab.selectedSchema ? Object.entries(Operations.resolve(tab.document, tab.selectedSchema).properties || {}) : []
                        delegate: RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            Label { text: modelData[0]; font.family: Theme.fontMono; Layout.maximumWidth: detail.width * 0.4; wrapMode: Text.Wrap }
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
