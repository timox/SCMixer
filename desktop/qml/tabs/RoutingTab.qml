import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../controls"
import "../controls/Contract.js" as Contract
import SCMixer.Theme

// Onglet Routage (lecture seule) : ce qui alimente les canaux de chaque source, et où vont Master et Cue,
// d'après l'API TimoxVasio. Les routes se modifient dans l'interface TimoxVasio.
Item {
    id: tab
    property var store: null
    property var vasio: null
    property var expandedSources: ({})

    readonly property var engine: store ? store.engine : ({})
    readonly property var sources: store ? store.sources : null
    function inputCaption(id) {
        for (let i = 0; i < sources.count; ++i) {
            const source = sources.get(i)
            const input = source.inputs?.find(p => p.id === id)
            if (input) return (source.displayName || source.name) + " · " + Contract.inputRange(input) + " · " + id
        }
        return id
    }
    function refresh() {
        if (vasio && engine.timoxVasio)
            vasio.refresh(engine.timoxVasio.apiUrl);
    }
    function feedsOf(channel) {
        var list = vasio ? vasio.inputs : [];
        for (var i = 0; i < list.length; ++i)
            if (list[i].channel === channel)
                return list[i].sources;
        return [];
    }
    function destinationsOf(channel) {
        var list = vasio ? vasio.outputs : [];
        for (var i = 0; i < list.length; ++i)
            if (list[i].channel === channel)
                return list[i].destinations;
        return [];
    }
    function describe(list) {
        if (list.length === 0)
            return "aucune route";
        return list.map(function (r) { return r.endpointId + (r.active ? "" : " (inactive)") + (r.mute ? " (muette)" : "") + (r.gainDb ? " " + r.gainDb + " dB" : ""); }).join(", ");
    }

    onVisibleChanged: if (visible) refresh()
    Connections {
        target: tab.store
        ignoreUnknownSignals: true
        function onEngineChanged() { if (tab.visible) tab.refresh() }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 10
        spacing: 8
        RowLayout {
            Toggle { label: "Actualiser"; onToggled: tab.refresh() }
            Text {
                text: "Les routes se modifient dans l'interface TimoxVasio."
                color: Theme.textSecondary
                font.pixelSize: Theme.fontSmall
            }
        }
        ErrorBanner { Layout.fillWidth: true; text: tab.vasio ? tab.vasio.error : "" }

        SectionButton {
            id: outputHeader
            title: qsTr("Destinations des sorties")
            expanded: true
            onClicked: expanded = !expanded
        }
        Column {
            Layout.fillWidth: true
            visible: outputHeader.expanded
            Repeater {
                model: [1, 2, 3, 4, 5, 6, 7, 8]
                delegate: Text {
                    required property int modelData
                    readonly property int masterFirst: tab.store && tab.store.outputChannels.master ? tab.store.outputChannels.master : 1
                    readonly property int cueFirst: tab.store && tab.store.outputChannels.cue ? tab.store.outputChannels.cue : 3
                    readonly property string bus: modelData === masterFirst ? "Master G" : modelData === masterFirst + 1 ? "Master D" : modelData === cueFirst ? "Cue G" : modelData === cueFirst + 1 ? "Cue D" : "Libre"
                    text: "Sortie " + modelData + " (" + bus + ") → " + tab.describe(tab.destinationsOf(modelData))
                    color: Theme.textPrimary
                    font.pixelSize: Theme.fontSmall
                }
            }
        }

        Text { text: "ENTRÉES DES SOURCES"; color: Theme.textSecondary; font.pixelSize: Theme.fontCaption; font.letterSpacing: 1 }
        ListView {
            id: sourceList
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 6
            model: tab.sources
            ScrollBar.vertical: Styled.ScrollBar {}
            delegate: Column {
                id: sourceRow
                required property var model
                width: sourceList.width
                spacing: 2
                SectionButton {
                    id: sourceHeader
                    objectName: "route-inputs-" + sourceRow.model.sourceId
                    width: parent.width - 16
                    title: qsTr("%1 (%n canal(s))", "", sourceRow.model.width).arg(sourceRow.model.name)
                    expanded: tab.expandedSources[sourceRow.model.sourceId] === true
                    onClicked: tab.expandedSources = Object.assign({}, tab.expandedSources,
                        { [sourceRow.model.sourceId]: !expanded })
                }
                Repeater {
                    model: sourceHeader.expanded ? sourceRow.model.inputs : []
                    delegate: Column {
                        id: pair
                        required property var modelData
                        width: sourceRow.width
                        readonly property var shared: modelData.sharedWith || []
                        readonly property var duplicates: modelData.sameNameAs || []
                        Text {
                            width: parent.width
                            wrapMode: Text.Wrap
                            color: pair.shared.length || pair.duplicates.length ? Theme.warn : Theme.textPrimary
                            text: sourceRow.model.name + " · " + pair.modelData.displayName + " · " + Contract.inputRange(pair.modelData)
                                  + (pair.shared.length ? qsTr(" · partagée") : "")
                                  + (pair.duplicates.length ? qsTr(" · nom en double") : "")
                            HoverHandler { id: hover }
                            Styled.ToolTip.visible: hover.hovered
                            Styled.ToolTip.text: [pair.modelData.id, ...pair.shared, ...pair.duplicates]
                                .map(id => tab.inputCaption(id)).join("\n")
                        }
                        Repeater {
                            model: pair.modelData.width
                            Text {
                                required property int index
                                readonly property int channel: pair.modelData.first + index
                                objectName: "route-channel-" + channel
                                width: pair.width
                                wrapMode: Text.Wrap
                                text: "  " + channel + " ← " + tab.describe(tab.feedsOf(channel))
                                color: Theme.textSecondary
                                font.pixelSize: Theme.fontSmall
                            }
                        }
                    }
                }
            }
        }
    }
}
