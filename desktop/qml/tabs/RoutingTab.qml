import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../controls"
import "../controls/Contract.js" as Contract
import SCMixer.Theme

// Onglet Routage : paire physique de Master et Cue (SCMixer crée ces routes dans TimoxVasio), puis, en lecture,
// ce qui alimente les canaux de chaque source et où vont les sorties de scsynth d'après l'API TimoxVasio.
Item {
    id: tab
    property var store: null
    property var vasio: null
    property var client: null
    property var physical: null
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
    readonly property bool asio: ["asio", "wasapi"].includes(engine?.audioBackend)
    readonly property bool pipeWire: engine?.audioBackend === "pipewire"
    function refresh() {
        if (pipeWire || asio) return
        if (vasio && client)
            vasio.refreshFromEngine(client.baseUrl);
        if (physical)
            physical.refresh();
    }
    function routingNote(output) {
        const routing = engine.routing || {};
        if (routing[output] === "missing")
            return qsTr("paire absente de TimoxVasio");
        if (routing[output] === "routed")
            return qsTr("routée");
        return "";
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
    // Pilotage par les événements (V7) : le moteur lit TimoxVasio et annonce routing.changed.
    Connections {
        target: tab.client
        function onEventReceived(type, data) { if (type === "routing.changed" && tab.visible) tab.refresh() }
    }

    ColumnLayout {
        visible: tab.asio
        anchors.fill: parent
        anchors.margins: Theme.space4
        spacing: Theme.space3
        SectionLabel { text: (tab.engine.audioBackend === "wasapi" ? "WASAPI · " : "ASIO · ") + (tab.engine.audioSelection?.outputName || tab.engine.audioSelection?.driver || "") }
        Text {
            Layout.fillWidth: true
            color: Theme.textPrimary
            font.pixelSize: Theme.fontNormal
            wrapMode: Text.WordWrap
            text: tab.engine.audioSelection?.only ? qsTr("%1 seul sur 1–2. Pour changer, arrêtez le moteur et choisissez le pilote.").arg(tab.engine.audioSelection.only)
                : qsTr("Sélectionnez les entrées dans Mixage. Les paires de sortie ci-dessous sont enregistrées dans la session.")
        }
        Repeater {
            model: tab.asio && !tab.engine.audioSelection?.only ? ["master", "cue"] : []
            delegate: RowLayout {
                id: directRow
                required property string modelData
                readonly property int first: tab.store?.outputChannels?.[modelData] || 0
                Text {
                    Layout.preferredWidth: 75
                    color: Theme.textPrimary
                    text: directRow.modelData === "master" ? qsTr("Master") : qsTr("Cue")
                }
                Styled.ComboBox {
                    Layout.preferredWidth: 240
                    Accessible.name: qsTr("Sorties directes de %1").arg(directRow.modelData)
                    model: [1,3,5,7].filter(n => n < (tab.engine.audioSelection?.outputs || 0)).map(n => n + "–" + (n+1))
                    currentIndex: directRow.first > 0 && directRow.first < count*2 ? (directRow.first-1)/2 : -1
                    displayText: currentIndex < 0 ? qsTr("Paire indisponible") : currentText
                    onActivated: index => {
                        currentIndex = Qt.binding(() => directRow.first > 0 && directRow.first < count*2 ? (directRow.first-1)/2 : -1)
                        if (tab.physical && index*2+1 !== directRow.first)
                            tab.physical.chooseAsio(directRow.modelData, index*2+1)
                    }
                }
            }
        }
        ErrorBanner { Layout.fillWidth: true; text: tab.physical ? tab.physical.error : "" }
        Item { Layout.fillHeight: true }
    }
    ColumnLayout {
        visible: tab.pipeWire
        anchors.fill: parent
        anchors.margins: Theme.space4
        spacing: Theme.space3
        SectionLabel { text: qsTr("Routage PipeWire · JACK") }
        Text {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            color: Theme.textPrimary
            font.pixelSize: Theme.fontNormal
            text: qsTr("Ouvrez qpwgraph ou Helvum. Reliez les sorties de votre application à SCMixer:in_1 et SCMixer:in_2. Dans Mixage, ajoutez une source sur les entrées 1 et 2.")
        }
        Text {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            color: Theme.textSecondary
            font.pixelSize: Theme.fontNormal
            text: qsTr("Reliez les ports SCMixer:out_N à votre périphérique d’écoute. Les numéros correspondent aux canaux choisis dans les destinations de Master et Cue. Vérifiez les liens après un redémarrage du moteur.")
        }
        Item { Layout.fillHeight: true }
    }
    ColumnLayout {
        visible: !tab.pipeWire && !tab.asio
        anchors.fill: parent
        anchors.margins: 10
        spacing: 8
        RowLayout {
            Text {
                text: qsTr("Les routes des sources se modifient dans l'interface TimoxVasio.")
                color: Theme.textSecondary
                font.pixelSize: Theme.fontSmall
            }
        }
        ErrorBanner { Layout.fillWidth: true; text: tab.vasio ? tab.vasio.error : "" }

        SectionLabel {
            text: tab.physical && tab.physical.driverName
                  ? qsTr("Sorties physiques (%1)").arg(tab.physical.driverName)
                  : qsTr("Sorties physiques")
        }
        ErrorBanner {
            Layout.fillWidth: true
            text: (tab.physical ? tab.physical.error : "") || (tab.engine.routing ? tab.engine.routing.error || "" : "")
        }
        Repeater {
            model: ["master", "cue"]
            delegate: RowLayout {
                id: destinationRow
                required property string modelData
                readonly property var pairs: tab.physical ? tab.physical.pairs : []
                readonly property string chosen: tab.store && tab.store.outputDestinations
                                                 ? tab.store.outputDestinations[modelData] || "" : ""
                // Une paire choisie mais absente reste affichée pour que le choix ne soit pas perdu en silence.
                readonly property var choices: [{ endpointId: "", name: qsTr("Aucune") }]
                    .concat(pairs)
                    .concat(chosen && !pairs.some(p => p.endpointId === chosen)
                            ? [{ endpointId: chosen, name: qsTr("%1 (absente)").arg(chosen) }] : [])
                Layout.fillWidth: true
                spacing: 8
                Text {
                    text: destinationRow.modelData === "master" ? qsTr("Master") : qsTr("Cue")
                    color: Theme.textPrimary
                    Layout.preferredWidth: 60
                }
                Styled.ComboBox {
                    objectName: "destination-" + destinationRow.modelData
                    Accessible.name: qsTr("Paire physique de %1").arg(destinationRow.modelData === "master" ? qsTr("Master") : qsTr("Cue"))
                    Layout.preferredWidth: 320
                    textRole: "name"
                    valueRole: "endpointId"
                    model: destinationRow.choices
                    currentIndex: destinationRow.choices.findIndex(c => c.endpointId === destinationRow.chosen)
                    onActivated: index => {
                        const endpointId = destinationRow.choices[index].endpointId;
                        if (tab.physical && endpointId !== destinationRow.chosen)
                            tab.physical.choose(destinationRow.modelData, endpointId);
                    }
                }
                Text {
                    text: tab.routingNote(destinationRow.modelData)
                    color: tab.engine.routing && tab.engine.routing[destinationRow.modelData] === "missing"
                           ? Theme.warn : Theme.textSecondary
                    font.pixelSize: Theme.fontSmall
                }
            }
        }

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

        SectionLabel { text: qsTr("Entrées des sources") }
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
                                  + (pair.modelData.feed ? qsTr(" · %1 %2").arg(pair.modelData.feed.application)
                                        .arg(tab.engine.routing && tab.engine.routing.feeds && tab.engine.routing.feeds[pair.modelData.id] === "waiting"
                                             ? qsTr("(en attente de l’application)") : "") : "")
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
