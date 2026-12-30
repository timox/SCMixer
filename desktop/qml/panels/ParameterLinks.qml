pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"

ColumnLayout {
    id: editor
    required property var lanes
    required property var target
    signal edited(var links)
    readonly property var links: target?.parameterLinks ?? []
    readonly property var controls: target?.hostParameters?.controls ?? []
    readonly property var sources: {
        const choices = []
        for (const lane of lanes) {
            lane.steps.forEach((step, i) => {
                if (step.id === target?.id || !step.hostParameters?.controls.length) return
                choices.push({step, label: qsTr("%1 · %2. %3").arg(lane.name).arg(i+1).arg(step.hostParameters.name)})
            })
        }
        return choices
    }
    readonly property var selected: controls[destination.currentIndex]
    readonly property var existing: links.find(link => link.targetControl === selected?.control)
    readonly property var source: sources[processor.currentIndex]?.step
    readonly property var parameter: source?.hostParameters.controls[parameterChoice.currentIndex]
    function label(field) {
        return field.unit ? qsTr("%1 (%2)").arg(field.label).arg(field.unit) : field.label
    }
    function chooseTarget() {
        processor.currentIndex = existing ? sources.findIndex(s => s.step.id === existing.sourceStep) : -1
        parameterChoice.currentIndex = existing && source
            ? source.hostParameters.controls.findIndex(c => c.control === existing.sourceControl) : -1
        amount.text = existing ? String(existing.depth) : ""
    }
    onTargetChanged: {
        destination.currentIndex = -1
        configure.checked = false
    }

    ActionButton {
        id: configure
        objectName: "vst3-parameter-links"
        checkable: true
        text: qsTr("Lier les réglages") + (editor.links.length ? " (" + editor.links.length + ")" : "")
    }
    ColumnLayout {
        Layout.fillWidth: true
        visible: configure.checked
        Label {
            visible: !editor.sources.length
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: qsTr("Ajoutez un autre traitement avec des réglages numériques pour créer une liaison.")
            color: Theme.textSecondary
        }
        ColumnLayout {
            Layout.fillWidth: true
            visible: editor.sources.length > 0
            Label { text: qsTr("Réglage à piloter") }
            Styled.ComboBox {
                id: destination
                objectName: "vst3-link-target"
                Accessible.name: qsTr("Réglage à piloter")
                Layout.fillWidth: true
                model: editor.controls.map(c => editor.label(c) + (editor.links.some(l => l.targetControl === c.control) ? qsTr(" · lié") : ""))
                currentIndex: -1
                displayText: currentIndex < 0 ? qsTr("Choisir un réglage") : currentText
                onActivated: editor.chooseTarget()
            }
            Label { text: qsTr("Traitement source") }
            Styled.ComboBox {
                id: processor
                objectName: "vst3-link-processor"
                Accessible.name: qsTr("Traitement source")
                Layout.fillWidth: true
                model: editor.sources.map(s => s.label)
                currentIndex: -1
                displayText: currentIndex < 0 ? qsTr("Choisir un traitement") : currentText
                onActivated: parameterChoice.currentIndex = -1
            }
            Label { text: qsTr("Réglage source") }
            Styled.ComboBox {
                id: parameterChoice
                objectName: "vst3-link-source"
                Accessible.name: qsTr("Réglage source")
                Layout.fillWidth: true
                enabled: !!editor.source
                model: (editor.source?.hostParameters.controls ?? []).map(c => editor.label(c))
                currentIndex: -1
                displayText: currentIndex < 0 ? qsTr("Choisir un réglage") : currentText
            }
            Label {
                text: editor.selected?.unit ? qsTr("Variation à ajouter (%1)").arg(editor.selected.unit) : qsTr("Variation à ajouter")
            }
            Styled.TextField {
                id: amount
                objectName: "vst3-link-depth"
                Accessible.name: qsTr("Variation à ajouter au maximum de la source")
                Layout.fillWidth: true
                placeholderText: qsTr("Valeur positive ou négative")
                validator: DoubleValidator { locale: "C" }
                readonly property double depth: Number.fromLocaleString(Qt.locale("C"), text)
            }
            Label {
                Layout.fillWidth: true
                visible: !!editor.selected
                wrapMode: Text.Wrap
                color: Theme.textSecondary
                text: !editor.selected ? "" : qsTr("Au minimum de la source, la valeur de base reste inchangée. Au maximum, la variation entière s’ajoute. Le résultat reste entre %1 et %2.")
                    .arg(editor.selected.min).arg(editor.selected.max)
            }
            Flow {
                Layout.fillWidth: true
                spacing: Theme.space2
                ActionButton {
                    objectName: "vst3-link-apply"
                    text: editor.existing ? qsTr("Modifier la liaison") : qsTr("Créer la liaison")
                    enabled: !!editor.selected && !!editor.parameter && amount.acceptableInput && Number.isFinite(Math.fround(amount.depth))
                    onClicked: {
                        const link = {sourceStep:editor.source.id, sourceControl:editor.parameter.control,
                            targetControl:editor.selected.control, depth:amount.depth}
                        editor.edited(editor.existing
                            ? editor.links.map(l => l.targetControl === link.targetControl ? link : l)
                            : editor.links.concat([link]))
                    }
                }
                ActionButton {
                    objectName: "vst3-link-remove"
                    text: qsTr("Retirer la liaison")
                    visible: !!editor.existing
                    onClicked: editor.edited(editor.links.filter(l => l.targetControl !== editor.selected.control))
                }
            }
        }
    }
}
