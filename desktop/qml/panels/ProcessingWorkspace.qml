import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import SCMixer.Viz
import "../controls"
import "../graphs"
import "pages"
import SCMixer.Theme

// Traitements d'une source ou d'une sortie : bandeau de la chaîne (GET …/processing-graph, relu à chaque
// changement de réglages), puis la page de l'étage choisi (graphe et réglages côte à côte), et les
// vumètres en gouttière. Les pages HP et LP d'une source sont réunies (« filters »).
Item {
    id: ws
    property var dspLibrary: null
    property var vstInserts: null
    property var client: null
    property var store: null
    property var curves: null
    property var waveformStream: null
    property Item waveformHost: null
    property Item responseHost: null
    readonly property real hauteurOndeRepliee: vizEnabled ? -1 : waveSection.implicitHeight
    readonly property real hauteurReponseRepliee: responseGraph.expanded ? -1 : responseGraph.implicitHeight
    property string scope: "source"
    property string target: ""
    property var source: null
    // Mesures de la source, fournies à part : les réglages (source) ne changent pas à chaque mesure.
    property var sourceMeter: ({ peakDb: -120, rmsDb: -120 })
    property string page: ""
    property var chain: []
    function showInserts(instanceId) {
        inserts.open(instanceId);
    }

    readonly property var parameters: store ? store.parameters : ({})
    property var dspTarget: null
    readonly property bool isSource: scope === "source"
    readonly property var output: !isSource && store ? (target === "master" ? store.master : store.cue) : ({})
    readonly property var processing: isSource ? (source ? source.processing : ({})) : output
    readonly property var variants: (isSource ? (source || ({})) : output).variants || ({})
    readonly property string base: isSource ? "/api/sources/" + target + "/processing/" : "/api/outputs/" + target + "/"
    readonly property string graphPath: isSource ? "/api/sources/" + target + "/processing-graph" : "/api/outputs/" + target + "/processing-graph"
    readonly property string vizPath: "/api/sources/" + target + "/viz"
    readonly property bool vizEnabled: isSource && !!source && source.vizEnabled === true
    readonly property var context: isSource && source ? { width: source.width, targetLabel: source.name } : ({})
    readonly property real sampleRate: store && store.runtime && store.runtime.sampleRateActual
                                       ? store.runtime.sampleRateActual
                                       : (store && store.engine.audioClock ? store.engine.audioClock.sampleRate : 0)
    readonly property var outputMeters: store && !isSource && store.outputMeters[target] ? store.outputMeters[target] : ({})
    readonly property var meters: isSource
        ? [{ label: "", peakDb: sourceMeter.peakDb, rmsDb: sourceMeter.rmsDb }]
        : [{ label: "L", peakDb: outputMeters.left ? outputMeters.left.peakDb : -120, rmsDb: outputMeters.left ? outputMeters.left.rmsDb : -120 },
           { label: "R", peakDb: outputMeters.right ? outputMeters.right.peakDb : -120, rmsDb: outputMeters.right ? outputMeters.right.rmsDb : -120 }]
    readonly property var unavailableModels: {
        var models = store && store.engine.models ? store.engine.models : {};
        var out = [];
        for (var name in models)
            if (models[name] !== true)
                out.push(name);
        return out;
    }

    function pageOf(stage) { return isSource && (stage === "hp" || stage === "lp") ? "filters" : stage; }
    function docsOf(stage) {
        for (var i = 0; i < chain.length; ++i)
            if (chain[i].stage === stage)
                return chain[i].docs || [];
        return [];
    }
    function stageDescriptor(name) {
        var scopeKey = isSource ? "source" : "output";
        return parameters[scopeKey] && parameters[scopeKey][name] ? parameters[scopeKey][name] : ({ fields: [] });
    }
    function refresh() { if (client && target !== "") client.get(graphPath); }
    function pagePreviewOverrides() {
        return pageLoader.item ? (pageLoader.item["chainPreviewOverrides"] || ({})) : ({});
    }
    function pick(stage) { page = pageOf(stage); }
    function ensurePage() {
        for (var i = 0; i < chain.length; ++i)
            if (pageOf(chain[i].stage) === page)
                return;
        page = chain.length > 0 ? pageOf(chain[0].stage) : "";
    }

    // Les réglages changent souvent pendant un glissement : la chaîne est relue au plus toutes les 150 ms.
    Timer { id: debounce; interval: 150; onTriggered: ws.refresh() }
    onGraphPathChanged: { chain = []; refresh(); }
    onVizPathChanged: if (waveformError) waveformError.text = ""
    onProcessingChanged: debounce.restart()
    onVariantsChanged: debounce.restart()
    Component.onCompleted: refresh()
    Connections {
        target: ws.client
        ignoreUnknownSignals: true
        function onResponseReceived(method, path, body) {
            if (method === "GET" && path === ws.graphPath) {
                ws.chain = body;
                ws.ensurePage();
            }
        }
        function onRequestFailed(method, path, code, message) {
            if (method === "PUT" && path === ws.vizPath)
                waveformError.text = message;
        }
    }

    ColumnLayout {
        id: inlinePanels
        anchors.fill: parent
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            Text {
                Layout.fillWidth: true
                text: ws.isSource
                      ? (ws.source ? ws.source.name + " — " + ws.source.id + " · " + (ws.source.width === 1 ? "canal " + ws.source.firstChannel
                         : "canaux " + ws.source.firstChannel + "–" + (ws.source.firstChannel + ws.source.width - 1)) : "")
                      : (ws.target === "master" ? "Master — sorties " + ((ws.store && ws.store.outputChannels.master) || 1) + "/" + (((ws.store && ws.store.outputChannels.master) || 1) + 1)
                         : "Cue — sorties " + ((ws.store && ws.store.outputChannels.cue) || 3) + "/" + (((ws.store && ws.store.outputChannels.cue) || 3) + 1))
                color: Theme.text
                font.pixelSize: Theme.fontTitle
                font.bold: true
            }
            ConfirmButton {
                objectName: "button-reset-target"
                visible: ws.target !== ""
                text: ws.isSource ? "Réinitialiser la source" : (ws.target === "master" ? "Réinitialiser Master" : "Réinitialiser Cue")
                confirmText: ws.isSource ? "Confirmer : toute la chaîne, volume compris" : "Confirmer : tous les étages, volume compris"
                onConfirmed: ws.client.post(ws.base + "reset")
            }
            ActionButton {
                objectName: "button-copy-master"
                visible: !ws.isSource && ws.target === "cue"
                label: "Copier Master → Cue"
                onClicked: ws.client.post("/api/outputs/cue/copy-master")
            }
        }

        ChainStrip {
            objectName: "chain"
            Layout.fillWidth: true
            chain: ws.chain
            currentPage: ws.page
            pageOf: ws.pageOf
            onPicked: function (stage) { ws.pick(stage) }
        }

        SourceInserts {
            dspLibrary: ws.dspLibrary
            id: inserts
            resource: ws.vstInserts
            Layout.fillWidth: true
            visible: ws.isSource && !!ws.source
            source: ws.isSource ? ws.source : null
            dspEnvelope: ws.parameters.internalSynthDefs?.mx_vst3_2 || null
            returnEnvelope: ws.parameters.internalSynthDefs?.mx_vst3_return_2 || null
            client: ws.client
            running: ws.store?.engine.status === "running" && ws.client?.connected === true
        }

        ColumnLayout {
            id: waveSection
            parent: ws.waveformHost || inlinePanels
            anchors.left: parent && parent === ws.waveformHost ? parent.left : undefined
            anchors.right: parent && parent === ws.waveformHost ? parent.right : undefined
            anchors.top: parent && parent === ws.waveformHost ? parent.top : undefined
            anchors.bottom: ws.vizEnabled && parent && parent === ws.waveformHost ? parent.bottom : undefined
            Layout.fillWidth: true
            Toggle {
                objectName: "button-waveform"
                visible: ws.isSource && !!ws.source
                enabled: !!ws.client && !!ws.store && ws.store.engine.status === "running"
                label: ws.vizEnabled ? qsTr("Arrêter l’onde en direct") : qsTr("Afficher l’onde en direct")
                hint: qsTr("Comparer le signal de cette source avant et après ses effets.")
                checked: ws.vizEnabled
                onToggled: function (enabled) {
                    waveformError.text = "";
                    ws.client.put(ws.vizPath, { enabled: enabled });
                }
            }

            ErrorBanner {
                id: waveformError
                Layout.fillWidth: true
                onDismissed: text = ""
            }

            Loader {
                objectName: "waveform-loader"
                Layout.fillWidth: true
                Layout.preferredHeight: active ? 144 : 0
                Layout.fillHeight: !!ws.waveformHost
                active: waveSection.visible && ws.vizEnabled && ws.source.vizIndex !== null
                visible: active
                sourceComponent: Rectangle {
                    color: Theme.panel
                    border.color: Theme.line
                    radius: Theme.radiusXl
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 4
                        Flow {
                            Layout.fillWidth: true
                            spacing: 8
                            ActionButton {
                                objectName: "wave-freeze"
                                label: wave.frozen ? qsTr("Reprendre le direct") : qsTr("Figer l’image")
                                enabled: wave.hasFrame
                                onClicked: wave.frozen = !wave.frozen
                            }
                            Styled.ComboBox {
                                id: rate
                                objectName: "wave-display-rate"
                                Accessible.name: qsTr("Cadence d’affichage de l’onde")
                                model: [qsTr("1 image/s"), qsTr("4 images/s"), qsTr("Cadence du flux")]
                                currentIndex: 1
                            }
                            Text { text: qsTr("Avant les effets"); color: Theme.signalPre; font.pixelSize: Theme.fontSmall }
                            Text { text: qsTr("Après les effets"); color: Theme.signalPost; font.pixelSize: Theme.fontSmall }
                        }
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 1; color: Theme.line }
                            WaveformView {
                                id: wave
                                displayInterval: [1000, 250, 0][rate.currentIndex] ?? 250
                                anchors.fill: parent
                                stream: ws.waveformStream
                                sourceId: ws.target
                                sourceIndex: ws.source ? (ws.source.vizIndex ?? -1) : -1
                                preColor: Theme.signalPre
                                postColor: Theme.signalPost
                            }
                        }
                    }
                }
            }
        }

        ChainResponseGraph {
            id: responseGraph
            objectName: "panel-chain-response"
            parent: ws.responseHost || inlinePanels
            anchors.fill: parent && parent === ws.responseHost ? parent : undefined
            Layout.fillWidth: true
            processing: ws.processing
            variants: ws.variants
            parameters: ws.parameters
            curves: ws.curves
            sampleRate: ws.sampleRate
            isSource: ws.isSource
            previewOverrides: ws.pagePreviewOverrides()
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 10
            // La page occupe toute la hauteur ; si son contenu dépasse (« Avancé » déplié, petit écran),
            // elle défile verticalement.
            Flickable {
                id: pageView
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: width
                contentHeight: Math.max(height, pageLoader.item ? pageLoader.item.implicitHeight : 0)
                boundsBehavior: Flickable.StopAtBounds
                interactive: contentHeight > height
                ScrollBar.vertical: Styled.ScrollBar { policy: pageView.interactive ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff }
            Loader {
                id: pageLoader
                objectName: "page-loader"
                width: pageView.width - (pageView.interactive ? 12 : 0)
                height: pageView.contentHeight
                sourceComponent: {
                    switch (ws.page) {
                    case "filters": return filtersPage;
                    case "eq": return eqPage;
                    case "inputCompressor": case "compressor": return compressorPage;
                    case "bandCompressor": return multibandPage;
                    case "infraHpf": case "sideHpf": return highPassPage;
                    case "clipper": case "limiter": return limiterPage;
                    case "input": case "smoothing": case "pitch": case "mix": return compactPage;
                    default: return null;
                    }
                }
            }
            }
            Rectangle {
                objectName: "gutter"
                Layout.fillHeight: true
                Layout.preferredWidth: 20 + ws.meters.length * 22
                color: Theme.panel; radius: Theme.radiusXl; border.color: Theme.line
                Row {
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 6
                    Repeater {
                        model: ws.meters
                        delegate: Column {
                            required property var modelData
                            height: parent.height
                            spacing: 2
                            Meter {
                                objectName: "meter-" + (modelData.label === "L" ? "left" : modelData.label === "R" ? "right" : "source")
                                height: parent.height - 16
                                implicitWidth: 16
                                peakDb: modelData.peakDb
                                rmsDb: modelData.rmsDb
                            }
                            Text { text: modelData.label; color: Theme.dim; font.pixelSize: Theme.fontSmall; anchors.horizontalCenter: parent.horizontalCenter }
                        }
                    }
                }
            }
        }
    }

    Component {
        id: filtersPage
        FiltersPage {
            dspLibrary: ws.dspLibrary
            dspTarget: ws.dspTarget
            client: ws.client; curves: ws.curves; parameters: ws.parameters
            processing: ws.processing; context: ws.context; sampleRate: ws.sampleRate; docsOf: ws.docsOf
            variants: ws.variants
        }
    }
    Component {
        id: eqPage
        EqPage {
            dspLibrary: ws.dspLibrary
            dspTarget: ws.dspTarget
            client: ws.client; curves: ws.curves; descriptors: ws.stageDescriptor("eq")
            value: ws.processing.eq || ({}); sampleRate: ws.sampleRate; docs: ws.docsOf("eq"); context: ws.context
        }
    }
    Component {
        id: compressorPage
        CompressorView {
            dspLibrary: ws.dspLibrary
            dspTarget: ws.dspTarget
            stage: ws.page
            client: ws.client; curves: ws.curves
            title: ws.stageDescriptor(ws.page).label || ""
            value: ws.processing[ws.page] || ({}); descriptors: ws.stageDescriptor(ws.page); docs: ws.docsOf(ws.page)
            unavailableOptions: ws.isSource ? [] : ws.unavailableModels
            appliedVariant: ws.variants[ws.page] || null
        }
    }
    Component {
        id: multibandPage
        MultibandPage {
            dspLibrary: ws.dspLibrary
            dspTarget: ws.dspTarget
            client: ws.client; curves: ws.curves; parameters: ws.parameters
            processing: ws.processing; sampleRate: ws.sampleRate; docs: ws.docsOf("bandCompressor")
        }
    }
    Component {
        id: highPassPage
        HighPassPage {
            dspLibrary: ws.dspLibrary
            dspTarget: ws.dspTarget
            stage: ws.page
            client: ws.client; curves: ws.curves; descriptors: ws.stageDescriptor(ws.page)
            value: ws.processing[ws.page] || ({}); sampleRate: ws.sampleRate; docs: ws.docsOf(ws.page)
            stageName: ws.page
            note: ws.page === "sideHpf" ? "sur le signal latéral (S)" : ""
        }
    }
    Component {
        id: limiterPage
        LimiterPage {
            dspLibrary: ws.dspLibrary
            dspTarget: ws.dspTarget
            stage: ws.page
            store: ws.store; output: ws.target
            client: ws.client; curves: ws.curves; descriptors: ws.stageDescriptor(ws.page)
            value: ws.processing[ws.page] || ({}); docs: ws.docsOf(ws.page); kind: ws.page
            appliedVariant: ws.variants[ws.page] || null
        }
    }
    Component {
        id: compactPage
        CompactPage {
            dspLibrary: ws.dspLibrary
            dspTarget: ws.dspTarget
            stage: ws.page
            client: ws.client; descriptors: ws.stageDescriptor(ws.page)
            value: ws.processing[ws.page] || ({}); context: ws.context; docs: ws.docsOf(ws.page)
            indicator: ws.isSource && ws.page === "mix" ? "stereo" : (ws.page === "pitch" ? "pitch" : "none")
        }
    }
}
