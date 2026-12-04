import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme

ColumnLayout {
    id: panel

    required property var store
    required property var client
    required property var resource
    required property var dspLibrary
    property var processingResources: null
    readonly property var sources: store?.sources || null
    property string sourceId: ""
    property var source: null
    readonly property string sourceName: source?.name || ""
    readonly property string selectedPath: inserts.selectedPath
    readonly property string insertionProblem: inserts.insertionProblem
    readonly property var processing: sourceId ? processingResources?.source(sourceId) : null
    readonly property bool running: store?.engine?.status === "running" && client?.connected === true
    spacing: Theme.space5

    function sync() {
        let i = sources ? sources.indexOf(sourceId) : -1
        if (i < 0 && sources?.count > 0) {
            i = 0
            for (let j = 0; j < sources.count; ++j) {
                if (sources.get(j).width === 2) { i = j; break }
            }
        }
        const data = i >= 0 ? sources.get(i) : null
        sourceId = data?.id || ""
        selector.currentIndex = i
        const next = data ? {id: data.id, name: data.displayName || data.name, width: data.width, inserts: data.inserts || []} : null
        if (JSON.stringify(next) !== JSON.stringify(source)) source = next
    }
    function chooseEffect(path) { inserts.chooseEffect(path) }
    function insertEffect(path) { return inserts.insertEffect(path) }
    function show(id, instanceId) {
        sourceId = id
        sync()
        inserts.open(instanceId)
    }
    function sourceCaption(data) {
        if (!data) return ""
        return [data.name, data.width === 2 ? qsTr("stéréo") : qsTr("%1 canaux").arg(data.width), (data.sourceId || data.id)].join(" · ")
    }
    function refreshPosition() { if (visible && running) processing?.refresh() }
    onProcessingChanged: Qt.callLater(refreshPosition)
    onRunningChanged: Qt.callLater(refreshPosition)
    Component.onCompleted: sync()
    onSourcesChanged: Qt.callLater(sync)
    onVisibleChanged: if (visible) { Qt.callLater(sync); Qt.callLater(refreshPosition) }

    Connections {
        target: panel.sources
        function onRowsInserted() { panel.sync() }
        function onRowsRemoved() { panel.sync() }
        function onModelReset() { panel.sync() }
        function onRowsMoved() { panel.sync() }
        function onDataChanged(first, last) {
            if (panel.visible && selector.currentIndex >= first.row && selector.currentIndex <= last.row)
                Qt.callLater(panel.sync)
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: Theme.space5
        Layout.leftMargin: Theme.space5
        Layout.rightMargin: Theme.space5
        Label { text: qsTr("Source"); color: Theme.textSecondary }
        Styled.ComboBox {
            id: selector
            objectName: "vst-source-choice"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Accessible.name: qsTr("Source des inserts VST3")
            model: panel.sources
            textRole: "name"
            displayText: panel.sourceCaption(panel.source)
            indicator: Label {
                x: selector.width - width - Theme.graphSectionGap
                y: (selector.height - height) / 2
                text: "▾"
                color: Theme.textSecondary
            }
            delegate: ItemDelegate {
                required property int index
                required property var model
                width: selector.popup.availableWidth
                text: panel.sourceCaption(model)
                Accessible.description: enabled ? "" : qsTr("L’insertion VST3 requiert une source stéréo.")
                enabled: model.width === 2
                highlighted: selector.highlightedIndex === index
                Styled.ToolTip.visible: hovered && !enabled
                Styled.ToolTip.text: qsTr("L’insertion VST3 requiert une source stéréo.")
            }
            onActivated: index => {
                const data = panel.sources?.get(index)
                if (data?.width === 2) panel.sourceId = data.id
                panel.sync()
            }
        }
    }
    ScrollView {
        id: scroller
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.leftMargin: Theme.space5
        Layout.rightMargin: Theme.space5
        clip: true
        contentWidth: availableWidth
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        SourceInserts {
            id: inserts
            width: scroller.availableWidth
            dspLibrary: panel.dspLibrary
            source: panel.source
            resource: panel.resource
            client: panel.client
            graph: panel.processing?.graph || []
            dspEnvelope: panel.store?.parameters?.internalSynthDefs?.mx_vst3_2 || null
            returnEnvelope: panel.store?.parameters?.internalSynthDefs?.mx_vst3_return_2 || null
            engineStatus: panel.store?.engine?.status || ""
        }
    }
    Label {
        Layout.fillWidth: true
        Layout.margins: Theme.space5
        Layout.topMargin: 0
        padding: Theme.graphSectionGap
        color: Theme.textPrimary
        font.pixelSize: Theme.fontSmall
        wrapMode: Text.Wrap
        textFormat: Text.StyledText
        text: qsTr("<b>Inserts temporaires.</b> Ni la session ni les presets ne les mémorisent. Ils ne valent que pour cette session du moteur.")
        background: Rectangle { radius: Theme.radiusMd; color: Theme.cautionBg }
    }
}
