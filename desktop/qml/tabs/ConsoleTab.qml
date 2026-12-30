import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../controls"
import "../panels"
import SCMixer.Theme

// Onglet Console : une tranche par source (largeur partagée de sourceStripWidth à sourceStripMaxWidth,
// défilement horizontal au-delà), puis les tranches Master et Cue, et la boîte de source. « Ajouter une source »
// est l'action principale de la barre ; le bouton de l'en-tête ne sert qu'où la barre ne la propose pas. Le nom de la source cadre la tranche sur la carte. Si la source affichée dans
// la boîte disparaît (preset, autre fenêtre), la boîte se ferme et un message l'indique.
Item {
    id: tab
    property var dspLibrary: null
    property var sourceCommands: null
    property var processingResources: null
    property bool includeOutputs: true
    property bool addVisible: true
    property var client: null
    property var store: null
    property string notice: ""
    signal processingRequested(string sourceId, string stage)
    signal outputProcessingRequested(string output, string stage)
    signal routingRequested()

    readonly property var sources: store ? store.sources : null
    property alias dialog: sourceDialog
    property alias list: stripList

    // Après la lecture initiale, seul le couloir signalé par le moteur est relu.
    property var monitors: []
    property int monitorEpoch: 0
    property var monitorReads: ({})
    readonly property bool monitoring: visible && !!client?.connected && store?.engine?.status === "running"
        && !!processingResources?.readLanes && !!processingResources?.readLane
    onMonitoringChanged: {
        const epoch = ++monitorEpoch
        monitors = []
        monitorReads = ({})
        if (!monitoring) return
        processingResources.readLanes(tab, (lanes, error) => {
            if (epoch !== monitorEpoch) return
            if (error) { notice = error; return }
            monitors = monitors.concat(lanes.filter(l => l.kind === "source" && !monitorReads[l.id]))
        })
    }
    function refreshMonitor(id, revision) {
        if (!id || monitors.some(l => l.id === id && l.revision >= revision)) return
        const epoch = monitorEpoch
        const read = (monitorReads[id] || 0) + 1
        monitorReads[id] = read
        processingResources.readLane(id, tab, (lane, error, code) => {
            if (epoch !== monitorEpoch || monitorReads[id] !== read) return
            if (error && code !== "NOT_FOUND") { notice = error; return }
            const next = monitors.filter(l => l.id !== id)
            if (!error && lane?.kind === "source") next.push(lane)
            if (next.length !== monitors.length || lane?.kind === "source") monitors = next
        })
    }
    Connections {
        target: tab.client
        ignoreUnknownSignals: true
        function onEventReceived(type, data) {
            if (tab.monitoring && type === "lanes.changed" && !data?.modelId)
                tab.refreshMonitor(data?.laneId, data?.revision)
        }
    }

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
        anchors.margins: Theme.space3
        spacing: Theme.space2

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.space2
            Badge {
                visible: !!tab.sources
                text: tab.sources?.count === 1 ? qsTr("1 source") : qsTr("%1 sources").arg(tab.sources?.count ?? 0)
            }
            Text {
                Layout.fillWidth: true
                text: tab.notice
                color: Theme.warn
                font.pixelSize: Theme.fontSmall
                elide: Text.ElideRight
            }
            ActionButton {
                id: narrow
                objectName: "narrow-strips"
                text: qsTr("Tranches étroites")
                checkable: true
            }
            ActionButton {
                objectName: "button-add"
                visible: tab.addVisible
                label: qsTr("+ Ajouter une source")
                Accessible.name: qsTr("Ajouter une source")
                onClicked: sourceDialog.openFor(null)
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
            readonly property bool needsHeight: strips.Layout.minimumHeight > height
            // Une barre peut prendre l'espace nécessaire à l'autre axe.
            readonly property real scrollGutter: needsHeight || (needsWidth && strips.Layout.minimumHeight + horizontalBar.implicitHeight > height)
                ? verticalBar.implicitWidth : 0
            readonly property real bottomGutter: needsWidth || (needsHeight && strips.implicitWidth + verticalBar.implicitWidth > width)
                ? horizontalBar.implicitHeight : 0
            contentWidth: Math.max(width, strips.implicitWidth + scrollGutter)
            contentHeight: Math.max(height, strips.Layout.minimumHeight + bottomGutter)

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
                spacing: Theme.space3
                ListView {
                    id: stripList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumWidth: currentItem ? currentItem.implicitWidth : 0
                    Layout.preferredHeight: tallestSource + 12
                    Layout.minimumHeight: minimumSourceHeight + 12
                    readonly property real minimumSourceHeight: {
                        var highest = 0;
                        for (var item of contentItem.children)
                            if (item instanceof SourceStrip)
                                highest = Math.max(highest, item.minimumContentHeight);
                        return highest;
                    }
                    readonly property real tallestSource: {
                        var highest = 0;
                        for (var item of contentItem.children)
                            if (item instanceof SourceStrip)
                                highest = Math.max(highest, item.implicitHeight);
                        return highest;
                    }
                    WheelHandler {
                        target: null
                        acceptedModifiers: Qt.NoModifier
                        enabled: stripList.contentWidth > stripList.width
                        onWheel: event => {
                            const delta = event.pixelDelta.y || event.angleDelta.y / 120 * 60
                            if (!delta || event.modifiers !== Qt.NoModifier) {
                                event.accepted = false
                                return
                            }
                            stripList.cancelFlick()
                            stripList.contentX = Math.max(stripList.originX, Math.min(
                                stripList.originX + stripList.contentWidth - stripList.width, stripList.contentX - delta))
                            event.accepted = true
                        }
                    }
                    orientation: ListView.Horizontal
                    flickableDirection: Flickable.HorizontalFlick
                    spacing: Theme.space3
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
                    delegate: SourceStrip {
                        dspLibrary: tab.dspLibrary
                        // Rôles lus par model.* : le rôle « width » (canaux) ne doit pas masquer la largeur de l'élément.
                        required property var model
                        // Les tranches se partagent la largeur, bornée (audit V-01).
                        width: narrow.checked ? 126 : Math.max(Theme.sourceStripWidth, Math.min(Theme.sourceStripMaxWidth,
                               (stripList.width - stripList.spacing * (stripList.count - 1)) / Math.max(1, stripList.count)))
                        height: Math.max(minimumContentHeight, viewport.height - viewport.bottomGutter - 12)
                        client: tab.client
                        parameters: tab.store ? tab.store.parameters : ({})
                        resource: tab.processingResources?.source(model.sourceId) || null
                        sourceId: model.sourceId
                        monitor: tab.monitors.find(l => l.sourceId === sourceId) ?? null
                        onSoloRequested: on => {
                            if (!monitor?.canSolo) return
                            tab.processingResources.monitorLane(monitor.id, {solo: on}, monitor.revision, tab, (data, error) => {
                                if (error) tab.notice = error
                            })
                        }
                        name: model.name
                        inputs: model.inputs
                        file: model.file ?? null
                        sourceCommands: tab.sourceCommands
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
                        Layout.minimumHeight: minimumContentHeight
                        Layout.maximumHeight: Math.max(minimumContentHeight, viewport.height - viewport.bottomGutter - 12)
                        Layout.alignment: Qt.AlignTop
                        Layout.bottomMargin: 12
                        resource: tab.processingResources?.output(modelData) || null
                        store: tab.store
                        output: modelData
                        onProcessingRequested: stage => tab.outputProcessingRequested(modelData,stage)
                        onRoutingRequested: tab.routingRequested()
                    }
                }
            }
        }
    }

    SourceDialog {
        id: sourceDialog
        onBackgroundResult: (ok, message) => {
            tab.notice = ok ? qsTr("Modification de source terminée.") : (message || qsTr("Modification non confirmée."))
        }
        resource: tab.sourceCommands
        client: tab.client
        sources: tab.sources
        asio: ["asio", "wasapi"].includes(tab.store?.engine?.audioBackend)
        pipeWire: tab.store?.engine?.audioBackend === "pipewire"
        device: tab.store?.inputDevice || ({})
    }
}
