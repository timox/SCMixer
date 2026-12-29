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
    property string modulationSource: ""
    readonly property var modulationChoices: (vstEffect?.lfoTargets ?? [])
        .filter(target => !vstModulations.some(lfo => lfo.parameter === target.parameter))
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
    function openModulation(source) {
        modulationParameter.currentIndex = 0
        modulationRate.clear()
        modulationRelease.clear()
        modulationDepth.clear()
        modulationSource = source
    }
    property var mixers: []
    function refreshMixers() {
        const choices = []
        for (let i=0; i<(sources?.count ?? 0); ++i) {
            const source = sources.get(i)
            const inputs = source.inputs || []
            if (inputs.length < 2 || !inputs.every(input => input.width === 2)) continue
            const pairs = inputs.map(input => input.first + "–" + (input.first + 1)).join(", ")
            choices.push({id:source.id, name:source.name || source.id, count:inputs.length, pairs})
        }
        mixers = choices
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
        function onSaved(request, name) {
            if (request === tab.pendingSave && nameField.text === name)
                nameField.clear()
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 10
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            Label { text: qsTr("Studio de design · Cible"); color: Theme.textSecondary }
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
            Flow {
                Layout.fillWidth: true
                visible: !!tab.modulationSource || tab.modulationChoices.length > 0 || tab.vstModulations.length > 0
                spacing: 6
                ActionButton {
                    objectName: "vst3-configure-lfo"
                    visible: !tab.modulationSource && tab.modulationChoices.length > 0
                    text: qsTr("Configurer un LFO")
                    onClicked: tab.openModulation("lfo")
                }
                ActionButton {
                    objectName: "vst3-configure-envelope"
                    visible: !tab.standaloneEffects && !tab.modulationSource && tab.modulationChoices.length > 0
                    text: qsTr("Configurer une enveloppe")
                    onClicked: tab.openModulation("envelope")
                }
                Label {
                    objectName: "vst3-pending-modulations"
                    visible: tab.vstModulations.length > 0
                    width: Math.min(implicitWidth, parent.width)
                    wrapMode: Text.Wrap
                    color: Theme.textSecondary
                    text: tab.vstModulations.map(m => tab.modulationName(m)).join(" · ")
                }
                ActionButton {
                    visible: !tab.modulationSource && tab.vstModulations.length > 0
                    text: qsTr("Retirer la dernière modulation")
                    onClicked: tab.vstModulations = tab.vstModulations.slice(0, -1)
                }
                DspSheetButton {
                    id: modulationSheet
                    objectName: "vst3-modulation-sheet"
                    descriptors: tab.vstEffect?.engine === "faust" ? DspDictionary.effectDescriptor(tab.vstEffect) : ({})
                    stage: tab.vstEffect?.variantId ?? ""
                    dspTarget: ({scope: "lane", targetId: ""})
                    context: ({width: hostWidth.currentIndex + 1, targetLabel: qsTr("Studio de design")})
                    hoveredControl: modulationDepthHover.hovered ? (modulationParameter.selection?.depthControl ?? "") : ""
                    visible: available
                }
            }
            GridLayout {
                Layout.fillWidth: true
                visible: !!tab.modulationSource
                columns: width < 440 ? 2 : 3
                Styled.ComboBox {
                    id: modulationParameter
                    objectName: "vst3-modulation-parameter"
                    Accessible.name: qsTr("Paramètre modulé")
                    Layout.fillWidth: true
                    model: tab.modulationChoices.map(target => target.parameter)
                    readonly property var selection: tab.modulationChoices[currentIndex]
                }
                Styled.TextField {
                    id: modulationRate
                    objectName: "vst3-modulation-rate"
                    Accessible.name: placeholderText
                    Layout.fillWidth: true
                    placeholderText: tab.modulationSource === "lfo" ? qsTr("Fréquence (Hz)") : qsTr("Attaque (ms)")
                    validator: DoubleValidator { bottom: 0; locale: "C" }
                    readonly property real value: acceptableInput ? Number.fromLocaleString(Qt.locale("C"), text) : 0
                    color: text && value <= 0 ? Theme.warn : Theme.textPrimary
                }
                Styled.TextField {
                    id: modulationRelease
                    objectName: "vst3-modulation-release"
                    visible: tab.modulationSource === "envelope"
                    Accessible.name: placeholderText
                    Layout.fillWidth: true
                    placeholderText: qsTr("Relâchement (ms)")
                    validator: DoubleValidator { bottom: 0; locale: "C" }
                    readonly property real value: acceptableInput ? Number.fromLocaleString(Qt.locale("C"), text) : 0
                    color: text && value <= 0 ? Theme.warn : Theme.textPrimary
                }
                Styled.TextField {
                    id: modulationDepth
                    objectName: "vst3-modulation-depth"
                    Accessible.name: placeholderText
                    Layout.fillWidth: true
                    placeholderText: modulationParameter.selection?.unit
                        ? qsTr("Profondeur (%1)").arg(modulationParameter.selection.unit) : qsTr("Profondeur")
                    validator: DoubleValidator {
                        locale: "C"
                        bottom: modulationParameter.selection?.min ?? 0
                        top: modulationParameter.selection?.max ?? 0
                    }
                    color: text && !acceptableInput ? Theme.warn
                        : modulationSheet.highlightedKeys.includes(modulationParameter.selection?.depthControl ?? "") ? Theme.focusRing
                        : Theme.textPrimary
                    HoverHandler { id: modulationDepthHover }
                }
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    color: Theme.textSecondary
                    text: modulationParameter.selection
                        ? qsTr("De %1 à %2").arg(modulationParameter.selection.min).arg(modulationParameter.selection.max) : ""
                }
                ActionButton {
                    objectName: "vst3-add-modulation"
                    text: qsTr("Ajouter la modulation")
                    enabled: !!modulationParameter.selection && modulationRate.value > 0 && modulationDepth.acceptableInput
                        && (tab.modulationSource === "lfo" || modulationRelease.value > 0)
                    onClicked: {
                        const selection = {
                            source: tab.modulationSource, parameter: modulationParameter.selection.parameter,
                            depth: Number.fromLocaleString(Qt.locale("C"), modulationDepth.text)
                        }
                        if (tab.modulationSource === "lfo") selection.rateHz = modulationRate.value
                        else {
                            selection.attackMs = modulationRate.value
                            selection.releaseMs = modulationRelease.value
                        }
                        tab.vstModulations = tab.vstModulations.concat([selection])
                        tab.modulationSource = ""
                    }
                }
                ActionButton {
                    text: qsTr("Annuler")
                    onClicked: tab.modulationSource = ""
                }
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
                        objectName: "optimize-model"
                        visible: !!modelData.withOutputs || modelData.deliveryTarget === "vst3"
                        text: qsTr("Ouvrir le studio…")
                        Accessible.description: qsTr("Ouvrir la maquette de la cible du modèle")
                        onClicked: tab.resource.preparePortable(modelData.id)
                    }
                    ConfirmButton {
                        objectName: "apply"
                        visible: !modelData.effectsOnly && modelData.deliveryTarget !== "vst3"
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
