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
    readonly property var sources: store?.sources || null
    property string sourceId: ""
    property var source: null
    function sync() {
        let i = sources ? sources.indexOf(sourceId) : -1
        if (i < 0 && sources?.count > 0) i = 0
        const data = i >= 0 ? sources.get(i) : null
        sourceId = data?.id || ""
        selector.currentIndex = i
        const next = data ? {id:data.id, name:data.name, width:data.width, inserts:data.inserts || []} : null
        if (JSON.stringify(next) !== JSON.stringify(source)) source = next
    }
    function chooseEffect(path) { inserts.expanded = true; inserts.pluginChoice = path }
    function show(id, instanceId) {
        sourceId = id
        sync()
        inserts.open(instanceId)
    }
    Component.onCompleted: sync()
    onSourcesChanged: Qt.callLater(sync)
    Connections {
        target: panel.sources
        function onRowsInserted() { panel.sync() }
        function onRowsRemoved() { panel.sync() }
        function onModelReset() { panel.sync() }
        function onDataChanged() { if (panel.visible) panel.sync() }
    }
    onVisibleChanged: if (visible) Qt.callLater(sync)
    RowLayout {
        Layout.fillWidth: true
        Label { text: qsTr("Source"); color: Theme.text }
        Styled.ComboBox {
            id: selector
            objectName: "vst-source-choice"
            Layout.fillWidth: true
            model: panel.sources
            textRole: "name"
            onActivated: index => { panel.sourceId = panel.sources.get(index).id; panel.sync() }
        }
    }
    Label {
        visible: !panel.source
        color: Theme.dim
        text: qsTr("Ajoutez une source pour y insérer un effet.")
    }
    ScrollView {
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        contentWidth: availableWidth
        visible: !!panel.source
        SourceInserts {
            id: inserts
            width: parent.width
            dspLibrary: panel.dspLibrary
            source: panel.source
            resource: panel.resource
            client: panel.client
            dspEnvelope: panel.store?.parameters.internalSynthDefs?.mx_vst3_2 || null
            returnEnvelope: panel.store?.parameters.internalSynthDefs?.mx_vst3_return_2 || null
            running: panel.store?.engine.status === "running" && panel.client?.connected === true
        }
    }
}
