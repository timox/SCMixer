import QtQuick

QtObject {
    id: model
    property var store
    property string scope
    property string stage
    property string selectedId
    property string originLabel
    property var originSnapshot
    property int sourceRevision: 0

    readonly property Connections changes: Connections {
        target: model.store?.sources || null
        function onConfigurationChanged() { ++model.sourceRevision }
    }
    readonly property var choices: {
        const entries = [{id:"", label:qsTr("Aucune cible"), snapshot:null}]
        if (!store) {
            if (selectedId) entries.push({id:selectedId, label:originLabel, snapshot:originSnapshot})
        } else if (scope === "source") {
            sourceRevision
            const sources = store.sources
            for (let i = 0; i < (sources?.count || 0); ++i) {
                const source = sources.get(i)
                if (source.processing?.[stage])
                    entries.push({id:source.id, label:source.displayName || source.name || source.id, snapshot:source.variants?.[stage]})
            }
        } else if (scope === "output") {
            for (const id of ["master", "cue"]) {
                const output = store[id]
                if (output?.[stage]) entries.push({id, label:output.displayName || (id === "master" ? qsTr("Master") : qsTr("Cue")), snapshot:output.variants?.[stage]})
            }
        }
        return entries
    }
    readonly property var current: choices.find(item => item.id === selectedId) || choices[0]
}
