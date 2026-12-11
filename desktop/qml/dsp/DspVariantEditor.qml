import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"

ColumnLayout {
    id: form
    objectName: "dsp-variant-editor"
    required property var editor
    property alias nameText: nameField.text
    property alias noteText: noteField.text
    property alias formulaText: formulaField.text
    property alias removeArmed: removeButton.armed
    readonly property bool applied: !!editor.target && !!editor.selected && editor.appliedVariant?.id === editor.selectedId
    readonly property bool older: applied && (editor.appliedVariant.formula !== editor.selected.formula
        || Object.keys(editor.selected.settings || {}).some(key => editor.appliedVariant.settings?.[key] !== editor.selected.settings[key]))
    readonly property bool canValidate: editor.editable && editor.idle && formulaField.length <= 4096 && !!formulaText.trim()
    readonly property var originArgs: editor.descriptors?.synthDefs?.find(model => model.id === editor.original?.model)?.args || []
    spacing: Theme.graphSectionGap

    GridLayout {
        Layout.fillWidth: true
        columns: form.width >= Theme.cellWidth * 3 && editor.editable ? 2 : 1
        columnSpacing: Theme.graphSectionGap
        rowSpacing: Theme.graphSectionGap
        Label { visible: editor.editable; text: qsTr("Nom"); color: Theme.textSecondary }
        Styled.TextField {
            id: nameField
            objectName: "dsp-variant-name"
            maximumLength: 60
            visible: editor.editable
            Layout.fillWidth: true
            readOnly: !editor.editable || !editor.idle
            Accessible.name: qsTr("Nom de la variante")
        }
        Label { visible: editor.editable; text: qsTr("Note"); color: Theme.textSecondary }
        TextArea {
            id: noteField
            objectName: "dsp-variant-note"
            visible: editor.editable
            Layout.fillWidth: true
            Layout.minimumHeight: Theme.graphBadgeSizeLarge * 2
            readOnly: !editor.editable || !editor.idle
            color: Theme.textPrimary
            textFormat: TextEdit.PlainText
            wrapMode: TextEdit.Wrap
            Accessible.name: qsTr("Note associée à la variante")
            background: Rectangle { color: Theme.bgPanel; radius: Theme.radiusControl; border.color: Theme.borderStrong }
        }
        Label {
            visible: !!editor.selected
            text: editor.editable ? qsTr("Formule") : qsTr("Formule d’origine")
            color: Theme.textSecondary
            wrapMode: Text.Wrap
            Layout.alignment: Qt.AlignTop
        }
        CodeView {
            Layout.fillWidth: true
            visible: !!editor.selected && !editor.editable
            code: form.formulaText
        }
        DspFormulaEditor {
            id: formulaField
            visible: editor.editable
            Layout.fillWidth: true
            Layout.minimumHeight: Theme.listRowHeight * 2
            readOnly: !editor.editable || !editor.idle
        }
    }
    Label {
        Layout.fillWidth: true
        visible: text !== ""
        objectName: "dsp-variant-error"
        text: editor.error
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        color: Theme.stateDangerText
    }
    Label {
        objectName: "dsp-variant-status"
        Layout.fillWidth: true
        visible: text !== ""
        text: !editor.connected ? qsTr("API indisponible.") : editor.resource.pending ? qsTr("En attente du moteur…")
            : editor.formulaConfirmed ? qsTr("Formule vérifiée par le moteur · origine : %1").arg(editor.original?.name || editor.selected.model)
              + (form.originArgs.length ? qsTr(" · arguments : %1").arg(form.originArgs.join(", ")) : "") : editor.status
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        color: editor.idle && editor.formulaConfirmed ? Theme.ok : Theme.textSecondary
    }
    Label {
        visible: editor.modified
        Layout.fillWidth: true
        text: qsTr("Brouillon · enregistrez les modifications avant de les appliquer à une cible.")
        color: Theme.textSecondary
        wrapMode: Text.Wrap
    }
    Flow {
        visible: editor.editable
        Layout.fillWidth: true
        spacing: Theme.graphControlGap
        ActionButton {
            objectName: "dsp-variant-validate"
            label: qsTr("Vérifier")
            enabled: form.canValidate
            onClicked: editor.validateDraft()
        }
        ActionButton {
            objectName: "dsp-variant-save"
            label: qsTr("Enregistrer")
            enabled: form.canValidate && editor.modified && !!form.nameText.trim() && noteField.length <= 4000
            onClicked: {
                const changes = {name: form.nameText.trim(), note: form.noteText}
                if (form.formulaText !== editor.selected.formula) changes.formula = form.formulaText
                editor.resource.save(editor.selectedId, changes)
            }
        }
        ActionButton {
            objectName: "dsp-variant-reset-formula"
            label: qsTr("Rétablir la formule d’origine")
            enabled: editor.editable && editor.idle && !!editor.original && form.formulaText !== editor.original.formula
            onClicked: {
                if (editor.selected.formula === editor.original.formula) form.formulaText = editor.original.formula
                else {
                    editor.restoringFormula = true
                    editor.resource.save(editor.selectedId, {formula: editor.original.formula})
                }
            }
        }
    }
    Rectangle {
        Layout.fillWidth: true
        visible: form.older
        implicitHeight: stale.implicitHeight + Theme.graphSectionGap * 2
        color: Theme.cautionBg
        radius: Theme.radiusControl
        Label {
            id: stale
            anchors.fill: parent
            anchors.margins: Theme.graphSectionGap
            text: qsTr("%1 applique encore l’état précédent de cette variante.").arg(editor.targetLabel)
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            color: Theme.warn
        }
    }
    Label {
        visible: editor.editable && !!editor.store
        text: qsTr("Cible d’application")
        color: Theme.textSecondary
    }
    Styled.ComboBox {
        id: targetPicker
        objectName: "dsp-variant-target"
        Layout.fillWidth: true
        visible: editor.editable && !!editor.store
        enabled: editor.idle && count > 1
        model: editor.targets.choices.map(row => Object.assign({}, row, {displayLabel:
            row.id && row.id !== row.label && editor.scope === "source" ? row.label + " · " + row.id : row.label}))
        textRole: "displayLabel"
        valueRole: "id"
        currentIndex: model.findIndex(row => row.id === editor.target)
        Accessible.name: qsTr("Cible d’application de la variante")
        onActivated: index => editor.targets.selectedId = valueAt(index)
    }
    Label {
        visible: editor.editable && !editor.target
        Layout.fillWidth: true
        text: editor.targets.choices.length > 1 ? qsTr("Choisissez une cible pour y appliquer la variante.")
                                                : qsTr("Aucune cible compatible disponible.")
        color: Theme.textSecondary
        wrapMode: Text.Wrap
    }
    Flow {
        visible: editor.editable
        Layout.fillWidth: true
        spacing: Theme.graphControlGap
        ActionButton {
            objectName: "dsp-variant-apply"
            label: form.older ? qsTr("Réappliquer à %1").arg(editor.targetLabel)
                 : editor.target ? qsTr("Appliquer à %1").arg(editor.targetLabel) : qsTr("Appliquer")
            width: Math.min(implicitWidth, parent.width)
            Accessible.description: label
            enabled: editor.editable && editor.idle && !!editor.target && !editor.modified
            onClicked: editor.applySelection()
        }
        ConfirmButton {
            id: removeButton
            objectName: "dsp-variant-delete"
            width: Math.min(implicitWidth, parent.width)
            text: qsTr("Supprimer…")
            confirmText: qsTr("Confirmer la suppression ?")
            Accessible.description: qsTr("Les presets et les cibles gardent leur copie.")
            onColor: Theme.stateDangerText
            enabled: editor.editable && editor.idle
            onConfirmed: editor.resource.remove(editor.selectedId)
        }
    }
    Label {
        visible: removeButton.armed
        Layout.fillWidth: true
        text: qsTr("Les presets et les cibles gardent leur copie.")
        wrapMode: Text.Wrap
        color: Theme.stateDangerText
    }
}
