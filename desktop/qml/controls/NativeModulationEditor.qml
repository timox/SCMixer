import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import SCMixer.Theme
import "../dsp"
import "../tabs/DspDictionary.js" as Dictionary

// Le contrat de modulation du catalogue est partagé par les modèles historiques
// et l'inspecteur de chaîne. Les valeurs sont confirmées par le propriétaire du modèle.
ColumnLayout {
    id: editor
    property var effect: null
    property string ownerKey: ""
    property var modulations: []
    property bool allowEnvelope: false
    property var context: ({})
    property var dspLibrary: null
    property string modulationSource: ""
    property int editingIndex: -1
    readonly property var modulationChoices: (effect?.lfoTargets ?? [])
        .filter(target => !modulations.some((m,i) => i !== editingIndex && m.parameter === target.parameter))
    signal edited(var values)
    function modulationName(m) {
        return m.source === "lfo" ? qsTr("LFO %1").arg(m.parameter) : qsTr("Enveloppe %1").arg(m.parameter)
    }
    function openModulation(source, index = -1) {
        editingIndex = index
        const current = index >= 0 ? modulations[index] : null
        modulationParameter.currentIndex = current ? modulationChoices.findIndex(t => t.parameter === current.parameter) : 0
        modulationRate.text = current ? String(source === "lfo" ? current.rateHz : current.attackMs) : ""
        modulationRelease.text = current?.releaseMs === undefined ? "" : String(current.releaseMs)
        modulationDepth.text = current ? String(current.depth) : ""
        modulationSource = source
    }
    function clearDraft() {
        editingIndex = -1
        modulationSource = ""
    }
    onEffectChanged: clearDraft()
    onOwnerKeyChanged: clearDraft()
    Flow {
        Layout.fillWidth: true
        visible: !!editor.modulationSource || editor.modulationChoices.length > 0 || editor.modulations.length > 0
        spacing: 6
        ActionButton {
            objectName: "vst3-configure-lfo"
            visible: !editor.modulationSource && editor.modulationChoices.length > 0
            text: qsTr("Configurer un LFO")
            onClicked: editor.openModulation("lfo")
        }
        ActionButton {
            objectName: "vst3-configure-envelope"
            visible: editor.allowEnvelope && !editor.modulationSource && editor.modulationChoices.length > 0
            text: qsTr("Configurer une enveloppe")
            onClicked: editor.openModulation("envelope")
        }
        Label {
            objectName: "vst3-pending-modulations"
            visible: editor.modulations.length > 0
            width: Math.min(implicitWidth, parent.width)
            wrapMode: Text.Wrap
            color: Theme.textSecondary
            text: editor.modulations.map(m => editor.modulationName(m)).join(" · ")
        }
        Repeater {
            model: editor.modulations
            delegate: ActionButton {
                required property var modelData
                required property int index
                visible: !editor.modulationSource
                text: qsTr("Modifier %1").arg(editor.modulationName(modelData))
                onClicked: editor.openModulation(modelData.source, index)
            }
        }
        ActionButton {
            visible: !editor.modulationSource && editor.modulations.length > 0
            text: qsTr("Retirer la dernière modulation")
            onClicked: editor.edited(editor.modulations.slice(0, -1))
        }
        DspSheetButton {
            id: modulationSheet
            objectName: "vst3-modulation-sheet"
            descriptors: editor.effect?.engine === "faust" ? Dictionary.effectDescriptor(editor.effect) : ({})
            stage: editor.effect?.variantId ?? ""
            dspTarget: ({scope: "lane", targetId: ""})
            context: editor.context
            dspLibrary: editor.dspLibrary
            hoveredControl: modulationDepthHover.hovered ? (modulationParameter.selection?.depthControl ?? "") : ""
            visible: available
        }
    }
    GridLayout {
        Layout.fillWidth: true
        visible: !!editor.modulationSource
        columns: width < 440 ? 2 : 3
        Styled.ComboBox {
            id: modulationParameter
            objectName: "vst3-modulation-parameter"
            Accessible.name: qsTr("Paramètre modulé")
            Layout.fillWidth: true
            model: editor.modulationChoices.map(target => target.parameter)
            readonly property var selection: editor.modulationChoices[currentIndex]
        }
        Styled.TextField {
            id: modulationRate
            objectName: "vst3-modulation-rate"
            Accessible.name: placeholderText
            Layout.fillWidth: true
            placeholderText: editor.modulationSource === "lfo" ? qsTr("Fréquence (Hz)") : qsTr("Attaque (ms)")
            validator: DoubleValidator { bottom: 0; locale: "C" }
            readonly property real value: acceptableInput ? Number.fromLocaleString(Qt.locale("C"), text) : 0
            color: text && value <= 0 ? Theme.warn : Theme.textPrimary
        }
        Styled.TextField {
            id: modulationRelease
            objectName: "vst3-modulation-release"
            visible: editor.modulationSource === "envelope"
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
            text: editor.editingIndex < 0 ? qsTr("Ajouter la modulation") : qsTr("Modifier la modulation")
            enabled: !!modulationParameter.selection && modulationRate.value > 0 && modulationDepth.acceptableInput
                && (editor.modulationSource === "lfo" || modulationRelease.value > 0)
            onClicked: {
                const selection = {
                    source: editor.modulationSource, parameter: modulationParameter.selection.parameter,
                    depth: Number.fromLocaleString(Qt.locale("C"), modulationDepth.text)
                }
                if (editor.modulationSource === "lfo") selection.rateHz = modulationRate.value
                else {
                    selection.attackMs = modulationRate.value
                    selection.releaseMs = modulationRelease.value
                }
                editor.edited(editor.editingIndex < 0 ? editor.modulations.concat([selection])
                    : editor.modulations.map((m,i) => i === editor.editingIndex ? selection : m))
                editor.editingIndex = -1
                editor.modulationSource = ""
            }
        }
        ActionButton {
            text: qsTr("Annuler")
            onClicked: { editor.editingIndex = -1; editor.modulationSource = "" }
        }
    }
}
