import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"
import SCMixer.Theme

Item {
    id: tab
    property var resource: null
    property bool connected: false
    property string parametersOperation: ""
    property var parameters: ({})
    property bool dictionaryShown: false
    readonly property var operations: readOperations(resource?.document || ({}))
    property var selectedOperation: null
    readonly property var dictionaryRows: dictionaryShown ? [
        [qsTr("Source"), parameters.source || ({})],
        [qsTr("Multibande"), (parameters.source || ({})).bandCompressor || ({})],
        [qsTr("Master et Cue"), parameters.output || ({})],
        [qsTr("Bancs de mesure"), parameters.bench || ({})],
        [qsTr("Moteur"), parameters.internalSynthDefs || ({})]
    ].reduce(function (rows, group) {
        return rows.concat(Object.keys(group[1]).filter(function (key) { return group[1][key].fields; }).map(function (key) {
            var stage = group[1][key];
            return { method: "DSP", path: group[0] + " / " + key, summary: stage.label, details: JSON.stringify(stage, null, 2) };
        }));
    }, []) : []
    readonly property var visibleOperations: {
        var query = search.text.toLowerCase().trim();
        return (dictionaryShown ? dictionaryRows : operations).filter(function (item) {
            return !query || (item.method + " " + item.path + " " + item.summary).toLowerCase().indexOf(query) >= 0;
        });
    }

    function load() {
        if (connected && resource) {
            resource.dismissError();
            resource.refresh();
        }
    }
    function readOperations(document) {
        var rows = [];
        var paths = document.paths || {};
        var methods = ["get", "put", "post", "patch", "delete"];
        for (var path in paths) {
            for (var i = 0; i < methods.length; ++i) {
                var method = methods[i];
                var operation = paths[path][method];
                if (!operation)
                    continue;
                rows.push({ method: method.toUpperCase(), path: path, summary: operation.summary || "", details: JSON.stringify({
                    tags: operation.tags || [], description: operation.description || "",
                    parameters: paths[path].parameters || [], operation: operation
                }, null, 2) });
            }
        }
        rows.sort(function (a, b) { return a.path.localeCompare(b.path) || a.method.localeCompare(b.method); });
        return rows;
    }
    onOperationsChanged: if (!dictionaryShown) selectedOperation = operations[0] || null
    onDictionaryRowsChanged: if (dictionaryShown) selectedOperation = dictionaryRows[0] || null
    onDictionaryShownChanged: if (!dictionaryShown) selectedOperation = operations[0] || null

    onVisibleChanged: if (visible) load()
    onConnectedChanged: if (visible && connected) load()
    Component.onCompleted: if (visible && connected) load()

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 10
        spacing: 8
        RowLayout {
            Layout.fillWidth: true
            ColumnLayout {
                Layout.fillWidth: true
                Text { text: tab.dictionaryShown ? qsTr("Dictionnaire DSP") : "API SCMixer"; color: Theme.text; font.pixelSize: Theme.fontTitle; font.bold: true }
                Text { objectName: "api-summary"; text: tab.dictionaryShown ? tab.parametersOperation : "OpenAPI " + (tab.operations.length ? "3.1 · " + tab.operations.length + " opérations" : "3.1"); color: Theme.dim; font.pixelSize: Theme.fontSmall }
            }
            Styled.TextField {
                id: search
                objectName: "api-search"
                Layout.preferredWidth: 320
                placeholderText: tab.dictionaryShown ? qsTr("Filtrer les étages DSP") : "Filtrer méthode, route ou résumé"
                Accessible.name: placeholderText
            }
            SectionButton {
                objectName: "toggle-dsp-dictionary"
                title: qsTr("Dictionnaire DSP")
                expanded: tab.dictionaryShown
                onClicked: { search.clear(); tab.dictionaryShown = !tab.dictionaryShown }
            }
            ActionButton { visible: !tab.dictionaryShown; label: "Actualiser"; onClicked: tab.load() }
        }
        ErrorBanner { Layout.fillWidth: true; text: tab.resource?.error || ""; onDismissed: tab.resource.dismissError() }
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 10
            ListView {
                id: operationList
                objectName: "api-operations"
                Layout.preferredWidth: 560
                Layout.fillHeight: true
                clip: true
                spacing: 4
                model: tab.visibleOperations
                ScrollBar.vertical: Styled.ScrollBar {}
                delegate: Button {
                    required property var modelData
                    width: ListView.view.width - 8
                    height: 58
                    text: modelData.method + "   " + modelData.path + "\n" + modelData.summary
                    onClicked: tab.selectedOperation = modelData
                }
            }
            Rectangle { Layout.fillHeight: true; implicitWidth: 1; color: Theme.line }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Text {
                    Layout.fillWidth: true
                    text: tab.selectedOperation ? tab.selectedOperation.method + "  " + tab.selectedOperation.path
                                               : tab.dictionaryShown ? qsTr("Dictionnaire indisponible") : "Sélectionne une opération"
                    color: Theme.text
                    font.pixelSize: Theme.fontNormal
                    font.bold: true
                    wrapMode: Text.WrapAnywhere
                }
                ScrollView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    TextArea {
                        text: tab.selectedOperation ? tab.selectedOperation.details : ""
                        readOnly: true
                        selectByMouse: true
                        wrapMode: TextEdit.NoWrap
                        font.family: "Consolas"
                        font.pixelSize: Theme.fontSmall
                        color: Theme.text
                        background: Rectangle { color: Theme.panel; radius: Theme.radiusMd; border.color: Theme.line }
                    }
                }
            }
        }
    }
}
