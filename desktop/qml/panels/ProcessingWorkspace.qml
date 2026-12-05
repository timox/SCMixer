import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../measures"
import "../controls"
import "../controls/Contract.js" as Contract
import "../graphs"
import "pages"
import SCMixer.Theme

// Traitements d'une source ou d'une sortie : bandeau de la chaîne (GET …/processing-graph, relu à chaque
// changement de réglages), puis la page de l'étage choisi (graphe et réglages côte à côte), et les
// vumètres en gouttière. L’égaliseur de source regroupe les bandes et les deux coupures.
Item {
    id: ws
    property var dspLibrary: null
    property var client: null
    property var store: null
    property var curves: null
    property var waveformStream: null
    property bool inlineMeasures: true
    property string scope: "source"
    property string target: ""
    property var source: null
    property string page: ""
    readonly property var chain: dspTarget?.graph || []

    readonly property var parameters: store ? store.parameters : ({})
    property var dspTarget: null
    readonly property bool isSource: scope === "source"
    readonly property var output: !isSource && store ? (target === "master" ? store.master : store.cue) : ({})
    readonly property var processing: isSource ? (source ? source.processing : ({})) : output
    readonly property var variants: (isSource ? (source || ({})) : output).variants || ({})
    readonly property var context: isSource && source ? { width: source.width, targetLabel: source.displayName || source.name } : ({})
    readonly property real sampleRate: store && store.runtime && store.runtime.sampleRateActual
                                       ? store.runtime.sampleRateActual
                                       : (store && store.engine.audioClock ? store.engine.audioClock.sampleRate : 0)
    readonly property var meterModel: store?.meterModel(isSource ? (source?.id ?? "") : target) ?? null
    readonly property var meterChannels: isSource ? ["source"] : ["left", "right"]
    readonly property var unavailableModels: {
        var models = store && store.engine.models ? store.engine.models : {};
        var out = [];
        for (var name in models)
            if (models[name] !== true)
                out.push(name);
        return out;
    }

    function pageOf(stage) { return stageDescriptor(stage).ui?.group || stage; }
    readonly property string selectedStage: chain.find(entry => pageOf(entry.stage) === page)?.stage || page
    readonly property var presentation: stageDescriptor(selectedStage).ui || ({})
    readonly property string channelLabel: Contract.outputChannelsLabel(store?.outputChannels, target)
    StagePageRegistry {
        id: registry
        pages: ({ compact: compactPage, eq: eqPage, dynamics: compressorPage,
                  multiband: multibandPage, highpass: highPassPage, limiter: limiterPage })
    }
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
    function refresh() { dspTarget?.refresh(); }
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
    onDspTargetChanged: refresh()
    onChainChanged: if (chain.length) ensurePage()
    onProcessingChanged: debounce.restart()
    onVariantsChanged: debounce.restart()


    ColumnLayout {
        anchors.fill: parent
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            Text {
                Layout.fillWidth: true
                text: ws.isSource
                      ? (ws.source ? (ws.source.displayName || ws.source.name) + " — " + ws.source.id + " · " + Contract.inputSummary(ws.source.inputs) : "")
                      : (ws.target === "master" ? "Master" : "Cue") + (ws.channelLabel ? " — " + ws.channelLabel : "")
                color: Theme.text
                font.pixelSize: Theme.fontTitle
                font.bold: true
            }
            ConfirmButton {
                objectName: "button-reset-target"
                visible: ws.target !== ""
                text: ws.isSource ? "Réinitialiser la source" : (ws.target === "master" ? "Réinitialiser Master" : "Réinitialiser Cue")
                confirmText: ws.isSource ? "Confirmer : toute la chaîne, volume compris" : "Confirmer : tous les étages, volume compris"
                onConfirmed: ws.dspTarget?.reset()
            }
            ActionButton {
                objectName: "button-copy-master"
                visible: !ws.isSource && ws.target === "cue"
                label: "Copier Master → Cue"
                onClicked: ws.dspTarget?.copyMasterToCue()
            }
        }

        ChainStrip {
            objectName: "chain"
            Layout.fillWidth: true
            chain: ws.chain
            currentPage: ws.page
            pageOf: ws.pageOf
            canBypass: stage => ws.stageDescriptor(stage).fields?.some(field => field.key === "enabled") ?? false
            onBypassToggled: (stage, on) => ws.dspTarget?.setEnabled(stage, !on)
            onPicked: function (stage) { ws.pick(stage) }
        }

        WaveformPanel {
            Layout.fillWidth: true
            visible: ws.inlineMeasures && ws.isSource
            source: ws.isSource ? ws.source : null
            dspTarget: ws.dspTarget
            waveformStream: ws.waveformStream
            canAcquire: !!ws.client && ws.store?.engine.status === "running"
        }
        ResponsePanel {
            target: ws.dspTarget
            objectName: "panel-chain-response"
            visible: ws.inlineMeasures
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
                active: ws.chain.length > 0
                objectName: "page-loader"
                width: pageView.width - (pageView.interactive ? 12 : 0)
                height: pageView.contentHeight
                sourceComponent: registry.resolve(ws.presentation.page)
            }
            }
            Rectangle {
                objectName: "gutter"
                Layout.fillHeight: true
                Layout.preferredWidth: 20 + ws.meterChannels.length * 22
                color: Theme.panel; radius: Theme.radiusXl; border.color: Theme.line
                Row {
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 6
                    Repeater {
                        model: ws.meterChannels
                        delegate: Column {
                            required property var modelData
                            height: parent.height
                            spacing: 2
                            Meter {
                                objectName: "meter-" + modelData
                                height: parent.height - 16
                                implicitWidth: 16
                                meterModel: ws.meterModel
                                channel: modelData
                            }
                            Text { text: modelData === "left" ? "L" : modelData === "right" ? "R" : ""; color: Theme.dim; font.pixelSize: Theme.fontSmall; anchors.horizontalCenter: parent.horizontalCenter }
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
            filtersComponent: ws.isSource ? filtersPage : null
            dspLibrary: ws.dspLibrary
            dspTarget: ws.dspTarget
            stage: ws.selectedStage
            client: ws.client; curves: ws.curves; descriptors: ws.stageDescriptor(ws.selectedStage)
            value: ws.processing[ws.selectedStage] || ({}); sampleRate: ws.sampleRate; docs: ws.docsOf(ws.selectedStage); context: ws.context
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
            stage: ws.selectedStage
            processing: ws.processing; sampleRate: ws.sampleRate; docs: ws.docsOf(ws.selectedStage)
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
            note: ws.presentation.context || ""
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
            value: ws.processing[ws.page] || ({}); docs: ws.docsOf(ws.page); graph: ws.presentation.graph || ""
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
            indicator: ws.presentation.indicator || "none"
        }
    }
}
