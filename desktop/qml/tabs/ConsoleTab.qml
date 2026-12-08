import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../controls"
import "../panels"
import SCMixer.Theme

// Onglet Console : une tranche par source (défilement horizontal), puis les tranches Master et Cue, et la
// boîte de source. Le bouton « Traitements » d'une tranche ouvre l'onglet Traitements sur cet élément. Si la source affichée dans
// la boîte disparaît (preset, autre fenêtre), la boîte se ferme et un message l'indique.
Item {
    id: tab
    property var dspLibrary: null
    property var sourceCommands: null
    property var processingResources: null
    property bool includeOutputs: true
    property var client: null
    property var store: null
    property string notice: ""
    signal processingRequested(string sourceId, string stage)
    signal outputProcessingRequested(string output, string stage)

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
            Text {
                Layout.fillWidth: true
                text: tab.notice
                color: Theme.warn
                font.pixelSize: Theme.fontSmall
                elide: Text.ElideRight
            }
            Text {
                text: tab.sources ? tab.sources.count + " source(s)" : ""
                color: Theme.textSecondary
                font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoSmall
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

            ScrollBar.vertical: Styled.ScrollBar {
                id: verticalBar
                policy: viewport.contentHeight > viewport.height ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
            }
            ScrollBar.horizontal: Styled.ScrollBar {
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
                    Layout.preferredHeight: tallestSource + 12
                    readonly property real tallestSource: {
                        var highest = 0;
                        for (var item of contentItem.children)
                            if (item instanceof SourceStrip)
                                highest = Math.max(highest, item.implicitHeight);
                        return highest;
                    }
                    orientation: ListView.Horizontal
                    flickableDirection: Flickable.HorizontalFlick
                    spacing: 8
                    clip: true
                    model: tab.sources
                    ScrollBar.horizontal: Styled.ScrollBar {
                        objectName: "sources-horizontal-scrollbar"
                        parent: viewport
                        anchors.left: parent.left
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: viewport.bottomGutter
                        width: Math.max(0, Math.min(stripList.width - viewport.contentX, viewport.width - viewport.scrollGutter))
                        policy: stripList.contentWidth > stripList.width && width > 0 ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
                    }
                    footer: AbstractButton {
                        id: addSource
                        objectName: "button-add"; width: Theme.sourceStripWidth; height: stripList.height - 12
                        Accessible.name: qsTr("Ajouter une source")
                        onClicked: sourceDialog.openFor(null)
                        background: ThemeCanvas {
                            readonly property bool focused: addSource.visualFocus
                            onFocusedChanged: requestPaint()
                            onPaint: {
                                const ctx = getContext("2d"); ctx.reset()
                                ctx.strokeStyle = focused ? Theme.focusRing : Theme.controlBorder
                                ctx.lineWidth = focused ? 2 : 1; ctx.setLineDash([4,3])
                                ctx.strokeRect(2,2,width-4,height-4)
                            }
                        }
                        contentItem: Column {
                            topPadding: Math.max(0,(addSource.height-52)/2)
                            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: "+"; color: Theme.accent; font.pixelSize: Theme.fontPanelTitle }
                            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: addSource.Accessible.name; color: Theme.textSecondary; font.pixelSize: Theme.fontNormal }
                        }
                    }
                    delegate: SourceStrip {
                        dspLibrary: tab.dspLibrary
                        // Rôles lus par model.* : le rôle « width » (canaux) ne doit pas masquer la largeur de l'élément.
                        required property var model
                        height: Math.max(implicitHeight, viewport.height - viewport.bottomGutter - 12)
                        client: tab.client
                        parameters: tab.store ? tab.store.parameters : ({})
                        resource: tab.processingResources?.source(model.sourceId) || null
                        sourceId: model.sourceId
                        name: model.name
                        inputs: model.inputs
                        warnings: model.warnings
                        channelCount: model.width
                        processing: model.processing
                        meterModel: tab.store?.meterModel(sourceId) ?? null
                        onProcessingRequested: stage => tab.processingRequested(sourceId,stage)
                        onEditRequested: sourceDialog.openFor(tab.sourceAt(sourceId))
                    }
                }
                Rectangle { visible: tab.includeOutputs; Layout.fillHeight: true; implicitWidth: 1; color: Theme.borderStrong }
                Repeater {
                    model: tab.includeOutputs ? ["master", "cue"] : []
                    delegate: OutputStrip {
                        dspLibrary: tab.dspLibrary
                        required property string modelData
                        Layout.fillHeight: true
                        Layout.maximumHeight: Math.max(implicitHeight, viewport.height - viewport.bottomGutter - 12)
                        Layout.alignment: Qt.AlignTop
                        Layout.bottomMargin: 12
                        resource: tab.processingResources?.output(modelData) || null
                        store: tab.store
                        output: modelData
                        onProcessingRequested: stage => tab.outputProcessingRequested(modelData,stage)
                    }
                }
            }
        }
    }

    SourceDialog {
        id: sourceDialog
        resource: tab.sourceCommands
        sources: tab.sources
        device: tab.store?.inputDevice || ({})
    }
}
