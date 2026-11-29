import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../controls"
import "../panels"
import "../controls/Theme.js" as Theme

// Onglet Console : une tranche par source (défilement horizontal), puis les tranches Master et Cue, et la
// boîte de source. Le bouton « Traitements » d'une tranche ouvre l'onglet Traitements sur cet élément. Si la source affichée dans
// la boîte disparaît (preset, autre fenêtre), la boîte se ferme et un message l'indique.
Item {
    id: tab
    property var client: null
    property var store: null
    property string notice: ""
    signal processingRequested(string sourceId)
    signal outputProcessingRequested(string output)

    readonly property var sources: store ? store.sources : null
    property alias dialog: sourceDialog
    property alias list: stripList

    function sourceAt(id) {
        var row = sources ? sources.indexOf(id) : -1;
        return row < 0 ? null : sources.get(row);
    }
    function checkOpenViews() {
        if (sourceDialog.opened && sourceDialog.source && sources.indexOf(sourceDialog.sourceId) < 0) {
            notice = "La source " + sourceDialog.sourceId + " a été supprimée ; la boîte d'édition est fermée.";
            sourceDialog.close();
        }
    }

    Connections {
        target: tab.sources
        function onRowsRemoved() { tab.checkOpenViews() }
        function onModelReset() { tab.checkOpenViews() }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 10
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            Toggle { objectName: "button-add"; label: "Ajouter une source"; onToggled: sourceDialog.openFor(null) }
            Text {
                Layout.fillWidth: true
                text: tab.notice
                color: Theme.warn
                font.pixelSize: Theme.fontSmall
                elide: Text.ElideRight
            }
            Text {
                text: tab.sources ? tab.sources.count + " source(s)" : ""
                color: Theme.dim
                font.pixelSize: Theme.fontSmall
            }
        }

        Flickable {
            id: viewport
            objectName: "console-viewport"
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.AutoFlickIfNeeded
            readonly property bool needsWidth: strips.implicitWidth > width
            readonly property bool needsHeight: strips.implicitHeight > height
            // Une barre peut prendre l'espace nécessaire à l'autre axe.
            readonly property real scrollGutter: needsHeight || (needsWidth && strips.implicitHeight + horizontalBar.implicitHeight > height)
                ? verticalBar.implicitWidth : 0
            readonly property real bottomGutter: needsWidth || (needsHeight && strips.implicitWidth + verticalBar.implicitWidth > width)
                ? horizontalBar.implicitHeight : 0
            contentWidth: Math.max(width, strips.implicitWidth + scrollGutter)
            contentHeight: Math.max(height, strips.implicitHeight + bottomGutter)

            ScrollBar.vertical: ScrollBar {
                id: verticalBar
                policy: viewport.contentHeight > viewport.height ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
            }
            ScrollBar.horizontal: ScrollBar {
                id: horizontalBar
                objectName: "console-horizontal-scrollbar"
                policy: viewport.contentWidth > viewport.width ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
            }

            RowLayout {
                id: strips
                width: viewport.contentWidth - viewport.scrollGutter
                height: viewport.contentHeight - viewport.bottomGutter
                spacing: 8
                ListView {
                    id: stripList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumWidth: currentItem ? currentItem.implicitWidth : 0
                    Layout.preferredHeight: currentItem ? currentItem.implicitHeight + 12 : 0
                    orientation: ListView.Horizontal
                    flickableDirection: Flickable.HorizontalFlick
                    spacing: 8
                    clip: true
                    model: tab.sources
                    ScrollBar.horizontal: ScrollBar {
                        objectName: "sources-horizontal-scrollbar"
                        parent: viewport
                        anchors.left: viewport.left
                        anchors.bottom: viewport.bottom
                        anchors.bottomMargin: viewport.bottomGutter
                        width: Math.max(0, Math.min(stripList.width - viewport.contentX, viewport.width - viewport.scrollGutter))
                        policy: stripList.contentWidth > stripList.width && width > 0 ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
                    }
                    delegate: SourceStrip {
                        // Rôles lus par model.* : le rôle « width » (canaux) ne doit pas masquer la largeur de l'élément.
                        required property var model
                        height: stripList.height - 12
                        client: tab.client
                        parameters: tab.store ? tab.store.parameters : ({})
                        sourceId: model.sourceId
                        name: model.name
                        firstChannel: model.firstChannel
                        channelCount: model.width
                        processing: model.processing
                        peakDb: model.peakDb
                        rmsDb: model.rmsDb
                        onProcessingRequested: tab.processingRequested(sourceId)
                        onEditRequested: sourceDialog.openFor(tab.sourceAt(sourceId))
                    }
                }
                Rectangle { Layout.fillHeight: true; implicitWidth: 1; color: Theme.line }
                Repeater {
                    model: ["master", "cue"]
                    delegate: OutputStrip {
                        required property string modelData
                        Layout.fillHeight: true
                        Layout.bottomMargin: 12
                        client: tab.client
                        store: tab.store
                        output: modelData
                        onProcessingRequested: tab.outputProcessingRequested(modelData)
                    }
                }
            }
        }
    }

    SourceDialog {
        id: sourceDialog
        client: tab.client
        anchors.centerIn: parent
    }
}
