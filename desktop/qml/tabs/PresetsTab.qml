import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../controls"
import "../dsp"
import "DspDictionary.js" as DspDictionary
import SCMixer.Theme

Item {
    id: tab
    required property var resource
    readonly property var buildInfo: resource?.portable ?? ({})
    property string probeError: ""
    function saveCurrentModel() {
        probeError = ""
        try {
            pendingSave = resource.saveModel(nameField.text, false, readProbes())
        } catch (error) {
            probeError = qsTr("Impossible de sauvegarder les sondes · %1").arg(error.message)
        }
    }
    property var readProbes: () => []
    property var sources: null
    property var engine: ({})
    property var physicalOutputs: null
    property var circuitSources: []
    readonly property var availableOutputChannels: {
        const reported = Number(engine?.audioSelection?.outputs ?? 0)
        if (Number.isInteger(reported) && reported > 0) return Array.from({length: reported}, (_, i) => i + 1)
        if (!engine?.audioSelection?.driver && engine?.audioBackend !== "pipewire" && engine?.audioBackend !== "wasapi")
            return Array.from(new Set((physicalOutputs?.pairs || []).flatMap(pair => pair.channels || []))).sort((a,b) => a-b)
        return []
    }
    signal circuitRequested(string id, string target, string name)
    readonly property alias circuitCreationDialog: circuitDialog
    function startCircuit(targetName) {
        tab.resource.dismissError()
        circuitDialog.deliveryTarget = targetName
        circuitNameField.clear()
        circuitDialog.ports = []
        circuitDialog.request = 0
        circuitSource.currentIndex = -1
        circuitCopy.currentIndex = -1
        if (targetName === "standalone" && physicalOutputs && !availableOutputChannels.length)
            physicalOutputs.refresh()
        circuitDialog.open()
    }
    property var parameters: ({})
    readonly property var vstEffects: Object.values(parameters?.source?.lp?.scDsp ?? {}).filter(effect => effect.vst3 === true)
        .concat(Object.values(parameters?.source ?? {}).concat(Object.values(parameters?.output ?? {}))
            .filter(stage => stage.vst3Effect).map(stage => stage.vst3Effect))
        .sort((a,b) => a.name.localeCompare(b.name))
    function acceptsWidth(effect, width) {
        return !!effect && (!effect.width || effect.width === width)
            && (effect.engine !== "faust" || (effect.inputs === width && effect.outputs === width))
    }
    readonly property bool standaloneEffects: target.currentIndex === 2
    readonly property var vstChoices: vstEffects.filter(effect => acceptsWidth(effect, hostWidth.currentIndex + 1)
        && (!standaloneEffects || !effect.sidechainWidth))
    readonly property var vstEffect: vstChoices[vstDsp.currentIndex]
    property var vstModulations: []
    property alias modulationSource: legacyModulation.modulationSource
    readonly property bool gainRangeValid: !vstEffect?.hostGainMax
        || (!!gainMax && gainMax.acceptableInput && Number(gainMax.text) >= 1 && Number.isFinite(Math.fround(Number(gainMax.text))))
    readonly property bool canAddVstDsp: !!vstEffect && !modulationSource && gainRangeValid && vstChain.length < 256
    onVstEffectChanged: {
        modulationSource = ""
        vstModulations = []
        if (gainMax) gainMax.text = "1"
    }
    property var vstChain: []
    readonly property bool vstWidthMismatch: vstChain.some(selection => {
        const id = typeof selection === "string" ? selection : selection.id
        const effect = vstEffects.find(entry => entry.variantId === id)
        return !acceptsWidth(effect, hostWidth.currentIndex + 1)
    })
    readonly property bool vstAuxiliary: vstChain.some(selection => {
        const id = typeof selection === "string" ? selection : selection.id
        return !!(vstEffects.find(effect => effect.variantId === id)?.sidechainWidth)
            || (selection.modulation ?? []).some(m => m.source === "envelope")
    })
    function effectName(id) {
        const key = typeof id === "string" ? id : id.id
        const effect = vstEffects.find(e => e.variantId === key)
        const modulations = id.modulation ?? []
        return (effect ? effect.name : key) + (id.profile ? " · " + id.profile : "")
            + (id.gainMax !== undefined ? qsTr(" · gain 0–%1×").arg(id.gainMax) : "")
            + (id.parallel ? qsTr(" · en parallèle") : "")
            + (modulations.length ? " · " + modulations.map(m => modulationName(m)).join(", ") : "")
    }
    function addVstDsp(parallel) {
        const selection = {id: vstEffect.variantId}
        if (vstProfile.currentIndex > 0) selection.profile = vstProfile.currentText
        if (parallel) selection.parallel = true
        if (vstModulations.length) selection.modulation = vstModulations
        if (vstEffect.hostGainMax) selection.gainMax = Number(gainMax.text)
        vstChain = vstChain.concat([Object.keys(selection).length === 1 ? selection.id : selection])
        vstModulations = []
    }
    function modulationName(m) {
        return m.source === "lfo" ? qsTr("LFO %1").arg(m.parameter) : qsTr("Enveloppe %1").arg(m.parameter)
    }
    property var mixers: []
    function refreshMixers() {
        const choices = [], all = []
        for (let i=0; i<(sources?.count ?? 0); ++i) {
            const source = sources.get(i)
            const inputs = source.inputs || []
            if (source.width > 0 && inputs.length) all.push({id:source.id, name:source.displayName || source.name || source.id, width:source.width})
            if (inputs.length < 2 || !inputs.every(input => input.width === 2)) continue
            const pairs = inputs.map(input => input.first + "–" + (input.first + 1)).join(", ")
            choices.push({id:source.id, name:source.name || source.id, count:inputs.length, pairs})
        }
        mixers = choices
        circuitSources = all
    }
    onSourcesChanged: refreshMixers()
    Connections {
        target: tab.sources
        function onConfigurationChanged() { tab.refreshMixers() }
    }
    signal renderRequested()
    property bool running: false
    property alias list: presetList
    property double pendingSave: 0

    onVisibleChanged: if (visible && resource) resource.refresh()
    Connections {
        target: tab.resource
        function onCircuitCreated(request, id, targetName, name) {
            if (request !== circuitDialog.request || !circuitDialog.visible) return
            circuitDialog.request = 0
            circuitDialog.close()
            tab.circuitRequested(id, targetName, name)
        }
        function onErrorChanged() {
            if (circuitDialog.request && tab.resource.error) circuitDialog.request = 0
        }
        function onSaved(request, name) {
            if (request === tab.pendingSave && nameField.text === name)
                nameField.clear()
        }
    }

    Styled.Dialog {
        id: circuitDialog
        objectName: "create-circuit-dialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        closePolicy: request ? Popup.NoAutoClose : Popup.CloseOnEscape
        title: deliveryTarget === "vst3" ? qsTr("Éditeur de chaîne VST3") : qsTr("Éditeur de chaîne Standalone")
        property string deliveryTarget: "vst3"
        property double request: 0
        property var ports: []
        readonly property bool host: deliveryTarget === "vst3"
        readonly property var selectedSource: tab.circuitSources[circuitSource.currentIndex]
        readonly property bool validPorts: ports.length > 0 && ports.every(p =>
            Array.from({length:p.width}, (_, i) => p.firstChannel+i).every(c => tab.availableOutputChannels.includes(c)))
        readonly property var copies: (tab.resource?.list || []).filter(p => p.circuit && p.deliveryTarget === deliveryTarget
            || deliveryTarget === "vst3" && p.circuitTemplate)
        readonly property var selectedCopy: copies[circuitCopy.currentIndex]
        function addPort() {
            const first = Number(portFirst.text), width = Number(portWidth.text)
            if (!portFirst.acceptableInput || !portWidth.acceptableInput || !Number.isInteger(first) || !Number.isInteger(width)) return
            const channels = Array.from({length:width}, (_, i) => first+i)
            if (!channels.every(c => tab.availableOutputChannels.includes(c)
                && !ports.some(p => c >= p.firstChannel && c < p.firstChannel+p.width))) return
            ports = ports.concat([{firstChannel:first,width:width}])
        }
        function create() {
            if (request || !circuitNameField.text.trim()) return
            const name = circuitNameField.text.trim()
            if (selectedCopy) request = tab.resource.copyCircuit(name, selectedCopy.id)
            else if (host) request = tab.resource.saveCircuit(name, "vst3", "", [])
            else if (selectedSource && validPorts)
                request = tab.resource.saveCircuit(name, "standalone", selectedSource.id, ports)
        }
        contentItem: ColumnLayout {
            spacing: Theme.space3
            Styled.TextField {
                id: circuitNameField
                objectName: "circuit-name"
                Layout.fillWidth: true
                placeholderText: qsTr("Nom du nouveau circuit")
                Accessible.name: placeholderText
                enabled: !circuitDialog.request
            }
            Label { text: qsTr("Base de travail"); color: Theme.textSecondary }
            Styled.ComboBox {
                id: circuitCopy
                objectName: "circuit-copy"
                Layout.fillWidth: true
                model: circuitDialog.copies.map(p => p.name)
                currentIndex: -1
                displayText: currentIndex < 0 ? qsTr("Circuit vide") : currentText
                enabled: !circuitDialog.request
            }
            ActionButton {
                text: qsTr("Circuit vide")
                visible: circuitCopy.currentIndex >= 0
                enabled: !circuitDialog.request
                onClicked: circuitCopy.currentIndex = -1
            }
            Label {
                visible: circuitDialog.host && !circuitDialog.selectedCopy
                text: qsTr("Entrée hôte stéréo · sortie stéréo · auxiliaire stéréo si utilisé")
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            }
            Label {
                visible: !!circuitDialog.selectedCopy
                text: qsTr("La copie conserve le circuit de départ. Le modèle d’origine reste intact.")
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            }
            ColumnLayout {
                visible: !circuitDialog.host && !circuitDialog.selectedCopy
                enabled: !circuitDialog.request
                Layout.fillWidth: true
                Label { text: qsTr("Source d’entrée"); color: Theme.textSecondary }
                Styled.ComboBox {
                    id: circuitSource
                    objectName: "circuit-source"
                    Layout.fillWidth: true
                    model: tab.circuitSources.map(s => qsTr("%1 · %2 canaux").arg(s.name).arg(s.width))
                    currentIndex: -1
                    displayText: currentIndex < 0 ? qsTr("Choisir une source") : currentText
                }
                Label {
                    text: qsTr("Ports de sortie")
                    color: Theme.textSecondary
                }
                Label {
                    visible: !tab.availableOutputChannels.length
                    text: qsTr("Aucune capacité de sortie annoncée. Sélectionnez le périphérique audio avant de créer le circuit.")
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    color: Theme.warn
                }
                RowLayout {
                    visible: tab.availableOutputChannels.length > 0
                    Styled.TextField {
                        id: portFirst
                        objectName: "circuit-port-first"
                        Layout.fillWidth: true
                        placeholderText: qsTr("Premier canal")
                        Accessible.name: placeholderText
                        validator: IntValidator { bottom: 1; top: tab.availableOutputChannels[tab.availableOutputChannels.length-1] || 1 }
                    }
                    Styled.TextField {
                        id: portWidth
                        objectName: "circuit-port-width"
                        Layout.fillWidth: true
                        placeholderText: qsTr("Nombre de canaux")
                        Accessible.name: placeholderText
                        validator: IntValidator { bottom: 1; top: tab.availableOutputChannels.length }
                    }
                    ActionButton {
                        objectName: "circuit-add-port"
                        text: qsTr("Ajouter")
                        enabled: portFirst.acceptableInput && portWidth.acceptableInput
                            && Array.from({length:Number(portWidth.text)}, (_, i) => Number(portFirst.text)+i).every(c =>
                                tab.availableOutputChannels.includes(c) && !circuitDialog.ports.some(p => c >= p.firstChannel && c < p.firstChannel+p.width))
                        onClicked: circuitDialog.addPort()
                    }
                }
                Repeater {
                    model: circuitDialog.ports
                    delegate: RowLayout {
                        required property var modelData
                        required property int index
                        Label {
                            Layout.fillWidth: true
                            text: qsTr("Canaux %1–%2").arg(modelData.firstChannel).arg(modelData.firstChannel+modelData.width-1)
                        }
                        ActionButton {
                            text: qsTr("Retirer")
                            onClicked: circuitDialog.ports = circuitDialog.ports.filter((p, i) => i !== index)
                        }
                    }
                }
            }
            ErrorBanner {
                Layout.fillWidth: true
                text: tab.resource?.error || ""
                onDismissed: tab.resource.dismissError()
            }
        }
        footer: Styled.DialogButtonBox {
            ActionButton {
                objectName: "create-circuit-confirm"
                text: circuitDialog.request ? qsTr("Création…") : qsTr("Créer et éditer")
                enabled: !circuitDialog.request && !!circuitNameField.text.trim()
                    && (circuitDialog.selectedCopy || circuitDialog.host || (circuitDialog.selectedSource && circuitDialog.validPorts))
                onClicked: circuitDialog.create()
            }
            ActionButton { text: qsTr("Annuler"); enabled: !circuitDialog.request; onClicked: circuitDialog.close() }
        }
    }
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 10
        spacing: 8

        Flow {
            Layout.fillWidth: true
            spacing: Theme.space2
            ActionButton {
                objectName: "open-vst3-chain-editor"
                text: qsTr("Éditeur de chaîne VST3…")
                onClicked: tab.startCircuit("vst3")
            }
            ActionButton {
                objectName: "open-standalone-chain-editor"
                text: qsTr("Éditeur de chaîne Standalone…")
                onClicked: tab.startCircuit("standalone")
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Label { text: qsTr("Modèles enregistrés · Cible"); color: Theme.textSecondary }
            Styled.ComboBox {
                id: target
                objectName: "model-delivery-target"
                Accessible.name: qsTr("Cible du modèle")
                model: [qsTr("Standalone"), qsTr("VST3"), qsTr("Chaîne autonome")]
                property string otherName: ""
                readonly property bool vst: currentIndex === 1
                onVstChanged: {
                    const previous = nameField.text
                    nameField.text = otherName
                    otherName = previous
                    tab.pendingSave = 0
                    tab.probeError = ""
                    if (tab.buildInfo.phase) tab.resource.dismissPortable()
                }
            }
            Label {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: tab.standaloneEffects ? qsTr("Effets sur entrée audio") : target.vst ? qsTr("Effets pour bus hôte") : qsTr("Circuit de la session")
                color: Theme.textSecondary
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Label { text: qsTr("Nom"); color: Theme.textSecondary }
            Styled.TextField {
                id: nameField
                objectName: "field-preset-name"
                Layout.fillWidth: true
                maximumLength: 60
                placeholderText: target.vst ? qsTr("Nom local du modèle VST3") : qsTr("Nom de la session ou du modèle")
            }
        }
        Flow {
            Layout.fillWidth: true
            spacing: 6
            Toggle {
                objectName: "button-save"
                visible: target.currentIndex === 0
                label: qsTr("Sauvegarder la session")
                onToggled: tab.pendingSave = tab.resource.save(nameField.text)
            }
            ActionButton {
                visible: target.currentIndex === 0
                objectName: "save-model"
                text: qsTr("Enregistrer comme modèle")
                onClicked: tab.saveCurrentModel()
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            visible: target.currentIndex !== 0
            RowLayout {
                Layout.fillWidth: true
                Label { text: tab.standaloneEffects ? qsTr("Entrée et sortie") : qsTr("Bus principal de l’hôte"); color: Theme.textSecondary }
                Styled.ComboBox {
                    id: hostWidth
                    objectName: "vst3-host-width"
                    model: [qsTr("Mono"), qsTr("Stéréo")]
                    currentIndex: 1
                }
            }
            RowLayout {
                Layout.fillWidth: true
                Styled.ComboBox {
                    id: vstDsp
                    objectName: "vst3-dsp-library"
                    Layout.fillWidth: true
                    model: tab.vstChoices.map(effect => effect.name)
                }
                Styled.ComboBox {
                    id: vstProfile
                    objectName: "vst3-dsp-profile"
                    visible: model.length > 1
                    model: [qsTr("Défaut")].concat(tab.vstEffect?.profiles ?? [])
                    onModelChanged: currentIndex = 0
                }
                ActionButton {
                    objectName: "vst3-add-dsp"
                    text: qsTr("Ajouter")
                    enabled: tab.canAddVstDsp
                    onClicked: tab.addVstDsp(false)
                }
                ActionButton {
                    objectName: "vst3-add-parallel-dsp"
                    text: qsTr("Ajouter en parallèle")
                    enabled: tab.canAddVstDsp
                    onClicked: tab.addVstDsp(true)
                }
            }
            RowLayout {
                Layout.fillWidth: true
                visible: !!tab.vstEffect?.hostGainMax
                Label {
                    text: qsTr("Gain maximal (×)")
                    color: Theme.textSecondary
                }
                Styled.TextField {
                    id: gainMax
                    objectName: "vst3-gain-max"
                    Accessible.name: qsTr("Gain maximal linéaire du modèle")
                    text: "1"
                    Layout.fillWidth: true
                    validator: DoubleValidator { locale: "C"; bottom: 1 }
                    inputMethodHints: Qt.ImhFormattedNumbersOnly
                }
                Label {
                    text: qsTr("1 = 0 dB ; 10 = +20 dB")
                    color: Theme.textSecondary
                }
            }
            NativeModulationEditor {
                id: legacyModulation
                Layout.fillWidth: true
                effect: tab.vstEffect
                modulations: tab.vstModulations
                allowEnvelope: !tab.standaloneEffects
                context: ({width: hostWidth.currentIndex + 1, targetLabel: qsTr("Modèle historique")})
                onEdited: values => tab.vstModulations = values
            }
            RowLayout {
                Layout.fillWidth: true
                Label {
                    objectName: "vst3-chain"
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: tab.vstChain.length ? tab.vstChain.map(id => tab.effectName(id)).join(" → ") : qsTr("Choisissez les DSP dans l’ordre du traitement.")
                    textFormat: Text.PlainText
                }
                ActionButton {
                    enabled: tab.vstChain.length > 0
                    text: qsTr("Retirer le dernier")
                    onClicked: tab.vstChain = tab.vstChain.slice(0, -1)
                }
            }
            RowLayout {
                Layout.fillWidth: true
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: tab.vstWidthMismatch
                        ? qsTr("Un DSP de la chaîne nécessite un bus stéréo.")
                        : tab.standaloneEffects
                        ? (tab.vstAuxiliary ? qsTr("Retirez le sidechain externe, qui nécessite un hôte.")
                           : qsTr("Ports audio configurables dans l’application. Les effets Acid utilisent leur tempo interne."))
                        : tab.vstAuxiliary
                        ? qsTr("Bus auxiliaire mono · raccordement du sidechain par l’hôte.")
                        : qsTr("L’hôte fournit les bus. Aucun périphérique, lecteur de fichier ou routage Master/Cue.")
                    color: Theme.textSecondary
                }
                ActionButton {
                    objectName: "create-vst3-model"
                    text: tab.standaloneEffects ? qsTr("Créer la chaîne autonome") : qsTr("Créer le modèle VST3")
                    enabled: nameField.text.trim().length > 0 && tab.vstChain.length > 0 && !tab.vstWidthMismatch
                        && !tab.modulationSource && !tab.vstModulations.length && !(tab.standaloneEffects && tab.vstAuxiliary)
                    onClicked: tab.pendingSave = tab.resource.saveEffects(nameField.text.trim(), hostWidth.currentIndex + 1, tab.vstChain, tab.standaloneEffects)
                }
            }
        }
        Label {
            visible: target.currentIndex === 0
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: qsTr("Enregistrer comme modèle conserve les sorties physiques Master et Cue et les sondes de la carte, sans historique. Appliquer remplace la session.")
            color: Theme.textSecondary
            font.pixelSize: Theme.fontSmall
        }
        Label {
            visible: target.currentIndex === 0
            text: qsTr("Créer un point de départ DJ")
            color: Theme.textPrimary
            font.weight: Font.DemiBold
        }
        RowLayout {
            visible: target.currentIndex === 0
            Layout.fillWidth: true
            Styled.ComboBox {
                id: mixer
                objectName: "mixer-source"
                Layout.fillWidth: true
                Accessible.name: qsTr("Entrées du mixeur DJ")
                model: [qsTr("Mix · 4 platines sur 1–8")].concat(tab.mixers.map(s => s.name + " · " + s.pairs))
                readonly property var source: tab.mixers[currentIndex-1]
            }
            ActionButton {
                objectName: "create-mix"
                enabled: mixer.currentIndex >= 0
                text: mixer.source ? qsTr("Séparer en %1 tranches DJ").arg(mixer.source.count) : qsTr("Créer le modèle de départ Mix")
                onClicked: {
                    const name = nameField.text.trim()
                    if (mixer.source)
                        tab.resource.saveMixer(name || qsTr("DJ · %1 tranches · %2").arg(mixer.source.count).arg(mixer.source.name).slice(0,60), mixer.source.id)
                    else
                        tab.resource.saveModel(name || qsTr("Mix · 4 platines"), true)
                }
            }
        }
        Label {
            visible: target.currentIndex === 0
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            color: Theme.textSecondary
            font.pixelSize: Theme.fontSmall
            text: (mixer.source ? qsTr("Le modèle de départ remplace %1 et ses traitements par des tranches DJ neutres (%2). Les autres sources restent dans la copie. ").arg(mixer.source.name).arg(mixer.source.pairs) : qsTr("Modèle de départ avec quatre platines neutres sur les entrées 1–8. "))
                + qsTr("Gain et fader à 0 dB, EQ neutre, VCF contourné, Cue coupé. Pour conserver vos réglages et traitements, utilisez « Enregistrer comme modèle ».")
        }
        Label {
            objectName: "model-notice"
            visible: !!text
            text: tab.resource?.modelNotice ?? ""
            textFormat: Text.PlainText
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            readonly property string details: tab.resource?.modelNoticeDetails ?? ""
            color: details ? Theme.warn : Theme.textPrimary
            HoverHandler { id: modelNoticeHover }
            Styled.ToolTip.visible: modelNoticeHover.hovered && !!details
            Styled.ToolTip.text: details
        }
        RowLayout {
            visible: target.currentIndex === 0
            Layout.fillWidth: true
            ActionButton {
                objectName: "session-render"
                text: qsTr("Rendu hors ligne…")
                enabled: tab.running
                onClicked: tab.renderRequested()
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: Theme.textSecondary
                text: tab.running && tab.enabled ? qsTr("Dans Couloirs, rendre une source fichier en WAV après le Master.")
                                                 : qsTr("Démarrez le moteur pour rendre une source fichier.")
            }
        }
        ErrorBanner { Layout.fillWidth: true; text: tab.probeError || tab.resource?.error || ""; onDismissed: { tab.probeError = ""; tab.resource.dismissError() } }

        ColumnLayout {
            visible: !!tab.buildInfo.phase
            Layout.fillWidth: true
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                textFormat: Text.PlainText
                text: (tab.buildInfo.phase === "error" ? qsTr("Maquette Mixer indisponible · %1") : qsTr("Maquette Mixer · %1"))
                      .arg(tab.buildInfo.name ?? "") + "\n" + (tab.buildInfo.message ?? "")
                color: tab.buildInfo.phase === "error" ? Theme.warn : Theme.textPrimary
            }
            Flow {
                Layout.fillWidth: true
                spacing: 6
                ActionButton {
                    text: qsTr("Fermer")
                    onClicked: tab.resource.dismissPortable()
                }
            }
        }
        ListView {
            id: presetList
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 4
            model: (tab.resource?.list || []).filter(item => tab.standaloneEffects ? item.effectsOnly : !item.effectsOnly && (item.deliveryTarget === "vst3") === (target.vst))
            delegate: Rectangle {
                required property var modelData
                objectName: "preset-" + modelData.id
                width: presetList.width
                height: 40
                radius: Theme.radiusControl
                color: Theme.bgSurface
                border.color: Theme.borderStrong
                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 8
                    Text { text: modelData.deliveryTarget === "vst3" ? qsTr("VST3 · %1").arg(modelData.name) : modelData.withOutputs ? qsTr("Standalone · %1").arg(modelData.name) : modelData.name; color: Theme.textPrimary; font.pixelSize: Theme.fontNormal; Layout.fillWidth: true; elide: Text.ElideRight }
                    Text { text: modelData.id + " · " + new Date(modelData.createdAt).toLocaleString(Qt.locale(), Locale.ShortFormat); color: Theme.textSecondary; font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal }
                    ActionButton {
                        objectName: "edit-circuit"
                        visible: !!modelData.circuit
                        text: qsTr("Éditer la chaîne…")
                        onClicked: tab.circuitRequested(modelData.id, modelData.deliveryTarget, modelData.name)
                    }
                    ActionButton {
                        objectName: "optimize-model"
                        visible: !!modelData.withOutputs || modelData.deliveryTarget === "vst3"
                        text: qsTr("Ouvrir le studio…")
                        Accessible.description: qsTr("Ouvrir la maquette de la cible du modèle")
                        onClicked: tab.resource.preparePortable(modelData.id)
                    }
                    ConfirmButton {
                        objectName: "apply"
                        visible: !modelData.circuit && !modelData.effectsOnly && modelData.deliveryTarget !== "vst3"
                        text: "Appliquer"
                        confirmText: modelData.withOutputs ? qsTr("Remplacer session et sorties") : qsTr("Remplacer la session")
                        onConfirmed: tab.resource.load(modelData.id)
                    }
                    ConfirmButton {
                        objectName: "delete"
                        text: "Supprimer"
                        confirmText: "Confirmer la suppression"
                        onConfirmed: tab.resource.remove(modelData.id)
                    }
                }
            }
        }
    }
}
