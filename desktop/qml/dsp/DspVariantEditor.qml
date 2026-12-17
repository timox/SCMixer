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
        || !sameControls(editor.appliedVariant.controls, editor.selected.controls)
        || Object.keys(editor.selected.settings || {}).some(key => editor.appliedVariant.settings?.[key] !== editor.selected.settings[key]))
    // Le brouillon conserve le texte, y compris les décimales en cours de saisie.
    property var controlRows: []
    function number(text) {
        const input = String(text).trim().replace(",", ".");
        return input ? Number(input) : NaN;
    }
    function sameControls(left, right) {
        return (left || []).length === (right || []).length && (left || []).every((c,i) =>
            ["name", "min", "max", "default"].every(k => c[k] === right[i][k]));
    }
    readonly property var controls: controlRows.map(c => ({
        name: c.name.trim(), min: number(c.min), max: number(c.max), "default": number(c["default"])
    }))
    readonly property bool controlsChanged: !sameControls(controls, editor.selected?.controls)
    readonly property bool validControls: controls.every((c,i) => /^[a-z][A-Za-z0-9_]*$/.test(c.name) && Number.isFinite(c.min)
        && Number.isFinite(c.max) && c.min < c.max && c.min <= c["default"] && c["default"] <= c.max
        && controls.findIndex(other => other.name === c.name) === i)
    function changeControl(index, key, text) {
        const next = controlRows.slice();
        next[index] = Object.assign({}, next[index], {[key]: text});
        controlRows = next;
    }
    readonly property bool canValidate: validControls && editor.editable && editor.idle && formulaField.length <= 4096 && !!formulaText.trim()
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
    ColumnLayout {
        Layout.fillWidth: true
        visible: editor.editable
        enabled: editor.idle
        Label {
            Layout.fillWidth: true
            color: Theme.textSecondary
            wrapMode: Text.Wrap
            text: qsTr("Pour ajouter un réglage de niveau, déclarez la variable niveau, entourez la formule existante de parenthèses puis ajoutez « * niveau ». Réglez ensuite la valeur sur chaque étape.")
        }
        Repeater {
            model: form.controlRows.length
            delegate: ColumnLayout {
                id: declaration
                required property int index
                Layout.fillWidth: true
                RowLayout {
                    Layout.fillWidth: true
                    Styled.TextField {
                        objectName: "variant-variable-name-" + declaration.index
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        placeholderText: qsTr("Nom de la variable")
                        Accessible.name: placeholderText
                        text: form.controlRows[declaration.index]?.name || ""
                        onTextEdited: form.changeControl(declaration.index, "name", text)
                    }
                    ActionButton {
                        objectName: "variant-variable-remove-" + declaration.index
                        text: qsTr("Retirer")
                        onClicked: form.controlRows = form.controlRows.filter((c,i) => i !== declaration.index)
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Repeater {
                        model: [{key:"min", title:qsTr("Minimum")}, {key:"default", title:qsTr("Défaut")}, {key:"max", title:qsTr("Maximum")}]
                        delegate: ColumnLayout {
                            id: bound
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Layout.preferredWidth: 1
                            Label {
                                Layout.fillWidth: true
                                color: Theme.textSecondary
                                text: bound.modelData.title
                                elide: Text.ElideRight
                            }
                            Styled.TextField {
                                objectName: "variant-variable-" + bound.modelData.key + "-" + declaration.index
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                Accessible.name: bound.modelData.title
                                text: String(form.controlRows[declaration.index]?.[bound.modelData.key] ?? "")
                                onTextEdited: form.changeControl(declaration.index, bound.modelData.key, text)
                            }
                        }
                    }
                }
            }
        }
        Label {
            visible: !form.validControls
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            color: Theme.warn
            text: qsTr("Utilisez un nom unique commençant par une minuscule, sans espace ni accent. Le défaut doit être compris entre deux bornes croissantes.")
        }
        ActionButton {
            objectName: "variant-variable-add"
            text: qsTr("Ajouter une variable")
            onClicked: form.controlRows = form.controlRows.concat([{name:"", min:"", max:"", "default":""}])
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
                if (form.formulaText !== editor.selected.formula || form.controlsChanged) changes.formula = form.formulaText
                if (form.controlsChanged) changes.controls = form.controls
                editor.resource.save(editor.selectedId, changes)
            }
        }
        ActionButton {
            objectName: "dsp-variant-publish"
            width: Math.min(implicitWidth, parent.width)
            label: editor.selected?.published ? qsTr("Retirer du dictionnaire local") : qsTr("Publier dans le dictionnaire local")
            enabled: editor.editable && editor.idle && !editor.modified
            onClicked: editor.resource.save(editor.selectedId, {published:!editor.selected.published})
        }
        ActionButton {
            objectName: "dsp-variant-reset-formula"
            label: qsTr("Rétablir la formule d’origine")
            enabled: editor.editable && editor.idle && !!editor.original && (form.formulaText !== editor.original.formula || !form.sameControls(form.controls, editor.original.controls))
            onClicked: {
                if (editor.selected.formula === editor.original.formula && form.sameControls(editor.selected.controls, editor.original.controls)) {
                    form.formulaText = editor.original.formula
                    form.controlRows = editor.original.controls || []
                }
                else {
                    editor.restoringFormula = true
                    editor.resource.save(editor.selectedId, {formula: editor.original.formula, controls: editor.original.controls || []})
                }
            }
        }
    }
    Label {
        Layout.fillWidth: true
        visible: editor.editable
        text: editor.selected?.published
            ? qsTr("Fiche locale publiée. Enregistrer met aussi la fiche à jour. La retirer conserve la variante dans la Bibliothèque.")
            : qsTr("Après enregistrement, vous pouvez publier la formule, sa note et ses réglages dans le dictionnaire de ce poste.")
        color: Theme.textSecondary
        wrapMode: Text.Wrap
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
        visible: editor.editable && !editor.effect && !!editor.store
        text: qsTr("Cible d’application")
        color: Theme.textSecondary
    }
    Styled.ComboBox {
        id: targetPicker
        objectName: "dsp-variant-target"
        Layout.fillWidth: true
        visible: editor.editable && !editor.effect && !!editor.store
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
        text: editor.effect ? qsTr("Ajoutez cette variante depuis Couloirs · Bibliothèque.")
             : editor.targets.choices.length > 1 ? qsTr("Choisissez une cible pour y appliquer la variante.")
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
            visible: !editor.effect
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
