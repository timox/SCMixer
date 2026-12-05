import QtQml

QtObject {
    id: context
    required property var sources
    required property string processingScope
    required property string processingId
    property bool followProcessing: false
    property string selectedScope: ""
    property string selectedId: ""
    property var choices: []
    readonly property var target: choices.find(entry => entry.scope === (followProcessing ? processingScope : selectedScope)
                                               && entry.id === (followProcessing ? processingId : selectedId)) || choices[0]
    property var source: null
    function refreshSource() {
        const index = target?.scope === "source" ? sources?.indexOf(target.id) : -1
        const next = index >= 0 ? sources.get(index) : null
        if (JSON.stringify(next) !== JSON.stringify(source)) source = next
    }
    function rebuild() {
        const entries = []
        for (let i = 0; i < (sources?.count || 0); ++i) {
            const s = sources.get(i)
            entries.push({scope: "source", id: s.id, width: s.width, label: s.displayName || s.name})
        }
        entries.push({scope: "output", id: "master", width: 2, label: "Master"}, {scope: "output", id: "cue", width: 2, label: "Cue"})
        if (JSON.stringify(entries) !== JSON.stringify(choices)) choices = entries
        refreshSource()
    }
    onTargetChanged: refreshSource()
    onSourcesChanged: rebuild()
    Component.onCompleted: rebuild()
    property Connections sourceChanges: Connections {
        target: context.sources || null
        function onConfigurationChanged() { context.rebuild() }
    }
}
