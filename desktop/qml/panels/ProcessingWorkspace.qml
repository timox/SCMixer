import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../measures"
import "../controls"
import "../espace"
import "../controls/Contract.js" as Contract
import "../graphs"
import "../dsp"
import "pages"
import SCMixer.Theme

// Traitements d'une source ou d'une sortie : bandeau de la chaîne (GET …/processing-graph, relu à chaque
// changement de réglages), puis la page de l'étage choisi (graphe et réglages côte à côte), et les
// vumètres en gouttière. Les deux coupures ont chacune leur page, indépendante de l’égaliseur.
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

    property var sheetRequest: null
    function openSheet(request) {
        sheetRequest = request
        Qt.callLater(() => sheetClose.forceActiveFocus())
    }
    function closeSheet() {
        const origin = sheetRequest?.origin
        sheetRequest = null
        origin?.forceActiveFocus()
    }
    onTargetChanged: sheetRequest = null
    onPageChanged: sheetRequest = null
    Shortcut {
        sequence: "Escape"
        enabled: !!ws.sheetRequest && ws.visible
        onActivated: ws.closeSheet()
    }
    function pageOf(stage) { return stageDescriptor(stage).ui?.group || stage; }
    readonly property var chainCards: {
        const cards = [];
        for (let i = 0; i < chain.length;) {
            const group = pageOf(chain[i].stage);
            const members = [];
            while (i < chain.length && pageOf(chain[i].stage) === group)
                members.push(chain[i++]);
            const main = members.find(entry => entry.stage === group);
            if (!main || members.length === 1) {
                cards.push(...members);
                continue;
            }
            const included = members.filter(entry => entry !== main);
            cards.push(Object.assign({},main,{members:included}));
        }
        return cards;
    }
    readonly property string selectedStage: chain.some(entry => entry.stage === page) ? page : chain.find(entry => pageOf(entry.stage) === page)?.stage || page
    readonly property var presentation: stageDescriptor(selectedStage).ui || ({})
    readonly property string channelLabel: Contract.outputChannelsLabel(store?.outputChannels, target)
    // Contexte de l'en-tête de page d'étape : « vlc · étape 6 sur 11 » (cartes de la bande d'étapes).
    readonly property string targetLabel: isSource ? (source?.displayName || source?.name || "") : (target === "master" ? "Master" : "Cue")
    readonly property int pageIndex: chainCards.findIndex(card => pageOf(card.stage) === page)
    readonly property string stageContext: pageIndex < 0 ? targetLabel
        : qsTr("%1 · étape %2 sur %3").arg(targetLabel).arg(pageIndex + 1).arg(chainCards.length)
    StagePageRegistry {
        id: registry
        pages: ({ compact: compactPage, eq: eqPage, filters: filtersPage, dynamics: compressorPage,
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
    property string pickedStage: ""
    function pick(stage) {
        page = pageOf(stage)
        pickedStage = stage
        Qt.callLater(revealStage)
    }
    function revealStage() {
        const panel = pageLoader.item?.settingsForStage?.(pickedStage)
        if (pageLoader.item?.reveal?.(panel)) {
            pageView.contentY = 0
            return
        }
        pageView.contentY = panel ? Math.max(0, Math.min(pageView.contentHeight-pageView.height,
            panel.mapToItem(pageView.contentItem,0,0).y)) : 0
    }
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
                color: Theme.textPrimary
                font.pixelSize: Theme.fontTitle
                font.weight: Font.DemiBold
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
            chain: ws.chainCards
            processingTarget: ws.dspTarget
            settings: ws.processing
            hasCurve: stage => !!ws.stageDescriptor(stage).ui?.graph
            currentPage: ws.page
            selectedStage: ws.pageOf(ws.pickedStage) === ws.page && ws.chainCards.some(card => card.stage === ws.pickedStage) ? ws.pickedStage : ws.selectedStage
            pageOf: ws.pageOf
            canBypass: stage => !!ws.stageDescriptor(stage).state?.field
            onBypassToggled: (stage, on) => {
                const state = ws.stageDescriptor(stage).state
                if (state.field === "enabled" && state.active === true) ws.dspTarget?.setEnabled(stage,!on)
                else ws.dspTarget?.setField(stage,state.field,on ? !state.active : state.active)
            }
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
            running: ws.store?.engine.status === "running"
            targetLabel: ws.isSource ? (ws.source?.displayName || ws.source?.name || "") : ws.target
            isSource: ws.isSource
            previewOverrides: ws.pagePreviewOverrides()
        }

        Zone {
            id: editorSplit
            objectName: "processing-editor-split"
            Layout.fillWidth: true
            Layout.fillHeight: true
            // La page occupe toute la hauteur ; si son contenu dépasse (« Avancé » déplié, petit écran),
            // elle défile verticalement.
            Flickable {
                id: pageView
                visible: !ws.sheetRequest || ws.width >= 650
                SplitView.fillWidth: true
                SplitView.minimumWidth: Math.min(220, editorSplit.width / 3)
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
                // Gouttière de défilement toujours réservée : la page d’étape change de mise en page selon sa largeur.
                width: pageView.width - Theme.space3
                height: pageView.contentHeight
                sourceComponent: registry.resolve(ws.presentation.page)
            }
            }
            Rectangle {
                objectName: "processing-sheet"
                SplitView.minimumWidth: Math.min(180, editorSplit.width / 3)
                SplitView.preferredWidth: 300
                SplitView.fillWidth: !pageView.visible
                visible: !!ws.sheetRequest?.sheet
                color: Theme.bgSurface; radius: Theme.radiusCard
                ColumnLayout {
                    anchors.fill: parent; anchors.margins: Theme.graphFramePadding
                    RowLayout {
                        Layout.fillWidth: true
                        Text { Layout.fillWidth: true; text: qsTr("Fiche DSP"); color: Theme.textStrong; font.weight: Font.DemiBold; font.pixelSize: Theme.fontTitle }
                        ActionButton {
                            label: "↗"; Accessible.name: qsTr("Détacher la fiche")
                            onClicked: {
                                const button = ws.sheetRequest.origin
                                ws.closeSheet()
                                button.openDetached()
                            }
                        }
                        ActionButton {
                            id: sheetClose
                            label: "×"; Accessible.name: qsTr("Fermer la fiche")
                            onClicked: ws.closeSheet()
                        }
                    }
                    readonly property var sheet: ws.sheetRequest?.sheet
                    readonly property var loadState: ws.chain.find(entry => entry.stage === sheet?.stage)
                    Text {
                        readonly property var model: parent.loadState
                        readonly property bool confirmed: !!model?.loadedModel && model.loadedModel === model.requestedModel
                        Layout.fillWidth: true; wrapMode: Text.Wrap
                        visible: !!model?.requestedModel
                        text: confirmed ? qsTr("Modèle %1 chargé ✓").arg(model.loadedModel)
                              : qsTr("Demandé %1 · chargé %2").arg(model?.requestedModel || "—").arg(model?.loadedModel || "—")
                        color: confirmed ? Theme.ok : Theme.warn; font.pixelSize: Theme.fontSmall
                    }
                    readonly property var advanced: (sheet?.descriptors.fields || []).filter(f =>
                        f.group === "advanced" && Contract.applies(f,sheet.value,sheet.context) &&
                        !["boolean","enum","string"].includes(f.type))
                    SectionButton {
                        id: showAdvanced
                        Layout.fillWidth: true
                        visible: parent.advanced.length > 0
                        title: qsTr("Réglages avancés · %1").arg(parent.advanced.length)
                        onClicked: expanded = !expanded
                    }
                    Styled.TextField {
                        id: filterAdvanced
                        visible: showAdvanced.visible && showAdvanced.expanded
                        Layout.fillWidth: true; placeholderText: qsTr("Filtrer les réglages")
                        Accessible.name: placeholderText
                    }
                    ListView {
                        id: advancedList
                        visible: filterAdvanced.visible
                        Layout.fillWidth: true; Layout.preferredHeight: Math.min(contentHeight,140)
                        clip: true
                        model: parent.advanced.filter(f => (f.label+" "+f.key).toLowerCase().includes(filterAdvanced.text.toLowerCase()))
                        delegate: RowLayout {
                            id: setting
                            required property var modelData
                            readonly property var sheet: ws.sheetRequest?.sheet
                            readonly property var value: sheet?.value?.[modelData.key]
                            readonly property var played: Contract.played(modelData,sheet?.value,value)
                            width: advancedList.width
                            Text {
                                Layout.fillWidth: true; elide: Text.ElideRight
                                text: setting.modelData.label; color: Theme.textSecondary; font.pixelSize: Theme.fontSmall
                            }
                            Styled.TextField {
                                id: exact
                                Layout.preferredWidth: 76
                                Accessible.name: setting.modelData.label
                                font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal
                                property bool invalid: false
                                color: invalid ? Theme.stateDangerText : Theme.textPrimary
                                Binding on text {
                                    when: !exact.activeFocus
                                    value: String(setting.played?.value ?? setting.value ?? "")
                                    restoreMode: Binding.RestoreNone
                                }
                                onTextEdited: invalid = false
                                onAccepted: {
                                    const descriptor = setting.modelData
                                    const v = Contract.stored(descriptor,setting.sheet.value,Number(text.trim().replace(",",".")))
                                    invalid = !text.trim() || !Number.isFinite(v) || v < descriptor.min || v > descriptor.max
                                    if (!invalid) {
                                        setting.sheet.dspTarget?.setField(setting.sheet.stage,descriptor.key,v)
                                        focus = false
                                    }
                                }
                                Keys.onEscapePressed: { invalid = false; focus = false }
                            }
                        }
                    }
                    Loader {
                        active: !!ws.sheetRequest?.sheet
                        Layout.fillWidth: true; Layout.fillHeight: true
                        sourceComponent: DspSheetView { sheet: ws.sheetRequest?.sheet; store: ws.store }
                    }
                }
            }
            Rectangle {
                objectName: "gutter"
                visible: !ws.sheetRequest
                SplitView.preferredWidth: 20 + ws.meterChannels.length * 22
                SplitView.minimumWidth: SplitView.preferredWidth
                SplitView.maximumWidth: SplitView.preferredWidth
                color: Theme.bgSurface; radius: Theme.radiusCard; border.color: Theme.borderStrong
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
                            Text { text: modelData === "left" ? "L" : modelData === "right" ? "R" : ""; color: Theme.textSecondary; font.pixelSize: Theme.fontSmall; anchors.horizontalCenter: parent.horizontalCenter }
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
            client: ws.client; store: ws.store
            stageContext: ws.stageContext; stage: ws.selectedStage
            descriptors: ws.stageDescriptor(ws.selectedStage)
            value: ws.processing[ws.selectedStage] || ({})
            variant: ws.variants[ws.selectedStage] || null
            context: ws.context; sampleRate: ws.sampleRate; docs: ws.docsOf(ws.selectedStage)
        }
    }
    Component {
        id: eqPage
        EqPage {
            chainSettings: ws.processing
            stageContext: ws.stageContext; store: ws.store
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
            stageContext: ws.stageContext; store: ws.store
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
            stageContext: ws.stageContext; store: ws.store
            stageTitle: ws.chainCards[ws.pageIndex]?.label || ""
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
            stageContext: ws.stageContext; store: ws.store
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
            stageContext: ws.stageContext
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
            stageContext: ws.stageContext; store: ws.store
            dspLibrary: ws.dspLibrary
            dspTarget: ws.dspTarget
            stage: ws.page
            client: ws.client; descriptors: ws.stageDescriptor(ws.page)
            value: ws.processing[ws.page] || ({}); context: ws.context; docs: ws.docsOf(ws.page)
            indicator: ws.presentation.indicator || "none"
        }
    }
}
