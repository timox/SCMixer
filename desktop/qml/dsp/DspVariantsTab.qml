import "../controls"
import "DspSheetModel.js" as SheetModel
import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import SCMixer.Theme

ScrollView {
    id: view
    required property var library
    required property string scope
    required property string stage
    required property string originTarget
    required property string originLabel
    property var store: null
    property var originSnapshot: null
    readonly property alias targets: targetModel
    readonly property string target: targetModel.current.id
    readonly property string targetLabel: targetModel.current.label
    DspVariantTargets {
        id: targetModel
        store: view.store; scope: view.scope; stage: view.stage
        selectedId: view.originTarget; originLabel: view.originLabel; originSnapshot: view.originSnapshot
    }
    property string modelId: ""
    readonly property var appliedVariant: targetModel.current.snapshot

    property var resource: null
    readonly property bool connected: resource?.connected ?? false
    readonly property var variants: resource?.entries || []
    property string selectedId: ""
    required property var drafts
    property bool copyOnOpen: false
    readonly property var selected: variants.find(function (entry) { return entry.id === selectedId; }) || null
    readonly property var original: selected ? variants.find(function (entry) {
        return entry.native && entry.model === view.selected.model;
    }) || null : null
    property bool restoringFormula: false
    readonly property bool idle: connected && !resource.pending
    readonly property bool editable: !!selected && !selected.native
    readonly property bool modified: editable && (nameField.text.trim() !== selected.name
                                                  || formulaField.text !== selected.formula
                                                  || noteField.text !== (selected.note || ""))
    property string error: ""
    property string status: ""

    clip: true
    contentWidth: availableWidth
    ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

    function keepDraft() {
        if (modified)
            drafts.set(selectedId, { name: nameField.text, formula: formulaField.text, note: noteField.text });
    }

    function select(id) {
        if (selectedId !== id) keepDraft();
        selectedId = id;
        var entry = drafts.get(id) || selected;
        drafts.delete(id);
        nameField.text = entry ? entry.name : "";
        formulaField.text = entry ? entry.formula || "" : "";
        noteField.text = entry ? entry.note || "" : "";
        removeButton.armed = false;
        error = "";
        status = "";
    }

    Component.onCompleted: {
        resource = library.variants(scope, stage, view);
        if (connected) resource.refresh();
    }
    Connections {
        target: view.resource
        function onConnectedChanged() {
            if (view.connected && !view.selected) view.resource.refresh();
        }
        function onPendingChanged() {
            if (view.resource.pending) { view.error = ""; view.status = ""; }
        }
        function onCompleted(action, entry) {
            switch (action) {
            case "list":
                view.select(view.selected ? view.selectedId : (SheetModel.initialVariant(view.variants, view.appliedVariant, view.modelId) || {}).id || "");
                if (view.copyOnOpen) {
                    view.copyOnOpen = false;
                    if (view.target) view.resource.copyCurrent(view.target);
                    else if (view.selectedId) view.resource.duplicate(view.selectedId);
                }
                break;
            case "copy":
                view.select(entry.id);
                view.status = qsTr("Variante créée.");
                break;
            case "save":
                if (view.restoringFormula) {
                    view.restoringFormula = false;
                    formulaField.text = entry.formula;
                    view.status = qsTr("Formule d’origine rétablie.");
                } else {
                    view.select(entry.id);
                    view.status = qsTr("Variante enregistrée.");
                }
                break;
            case "remove":
                view.select((view.variants[0] || {}).id || "");
                view.status = qsTr("Variante supprimée.");
                break;
            case "validate":
                if (entry.valid === true) view.status = qsTr("Formule vérifiée par le moteur.");
                else view.error = qsTr("La validation n’a pas été confirmée.");
                break;
            case "apply":
                view.status = qsTr("Variante appliquée.");
                break;
            }
        }
        function onFailed(message) {
            view.restoringFormula = false;
            view.error = message;
        }
    }

    GridLayout {
        id: layout
        width: view.availableWidth
        columns: width < Theme.listRowHeight * 14 ? 1 : 2
        columnSpacing: Theme.graphFramePadding
        DspVariantActions {
            editor: view
            Layout.alignment: Qt.AlignTop
            Layout.preferredWidth: layout.columns === 2 ? Theme.listRowHeight * 5 : layout.width
            Layout.fillWidth: layout.columns === 1
        }
        ColumnLayout {
            Layout.alignment: Qt.AlignTop
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            spacing: Theme.graphSectionGap
            Label {
                visible: view.editable
                text: qsTr("Nom")
            }
            Styled.TextField {
                id: nameField
                objectName: "dsp-variant-name"
                maximumLength: 60
                visible: view.editable
                Layout.fillWidth: true
                readOnly: !view.editable || !view.idle
                Accessible.name: qsTr("Nom de la variante")
            }
            Label {
                Layout.fillWidth: true
                visible: !!view.selected
                text: view.scope === "source" && (view.stage === "hp" || view.stage === "lp")
                      ? qsTr("Dans la formule, dry est le signal qui entre dans ce filtre. Il inclut les traitements placés en amont.")
                      : qsTr("Formule · expression de signal SuperCollider. Utilisez les paramètres et appels DSP de la fiche.")
                wrapMode: Text.Wrap
            }
            CodeView {
                Layout.fillWidth: true
                visible: !!view.selected && !view.editable
                code: formulaField.text
            }
            DspFormulaEditor {
                id: formulaField
                visible: !!view.selected && view.editable
                Layout.fillWidth: true
                Layout.minimumHeight: 100
                readOnly: !view.editable || !view.idle
            }
            Label {
                visible: view.editable
                text: qsTr("Note associée à la variante")
            }
            TextArea {
                id: noteField
                objectName: "dsp-variant-note"
                visible: view.editable
                Layout.fillWidth: true
                Layout.minimumHeight: 56
                readOnly: !view.editable || !view.idle
                color: Theme.text
                textFormat: TextEdit.PlainText
                wrapMode: TextEdit.Wrap
                Accessible.name: qsTr("Note associée à la variante")
                background: Rectangle { color: Theme.bg; radius: Theme.radiusMd; border.color: Theme.line }
            }
            Flow {
                visible: view.editable
                Layout.fillWidth: true
                spacing: 6
                ActionButton {
                    objectName: "dsp-variant-validate"
                    text: qsTr("Vérifier la formule")
                    enabled: view.editable && view.idle && formulaField.length <= 4096 && formulaField.text.trim() !== ""
                    onClicked: view.resource.validate(view.selectedId, formulaField.text)
                }
                ActionButton {
                    objectName: "dsp-variant-save"
                    text: qsTr("Enregistrer les modifications")
                    enabled: view.modified && view.idle && nameField.text.trim() !== "" && noteField.length <= 4000 && formulaField.length <= 4096 && formulaField.text.trim() !== ""
                    onClicked: {
                        var changes = { name: nameField.text.trim(), note: noteField.text };
                        if (formulaField.text !== view.selected.formula)
                            changes.formula = formulaField.text;
                        view.resource.save(view.selectedId, changes);
                    }
                }
                ActionButton {
                    objectName: "dsp-variant-reset-formula"
                    text: qsTr("Rétablir la formule d’origine")
                    enabled: view.editable && view.idle && !!view.original
                             && formulaField.text !== view.original.formula
                    onClicked: {
                        if (view.selected.formula === view.original.formula)
                            formulaField.text = view.original.formula;
                        else {
                            view.restoringFormula = true;
                            view.resource.save(view.selectedId, { formula: view.original.formula });
                        }
                    }
                }
                ConfirmButton {
                    id: removeButton
                    objectName: "dsp-variant-delete"
                    text: qsTr("Supprimer la variante")
                    confirmText: qsTr("Supprimer ? Les cibles et presets gardent leur copie")
                    enabled: view.editable && view.idle
                    onConfirmed: view.resource.remove(view.selectedId)
                }
            }
            Label {
                visible: view.editable && !!view.original
                text: qsTr("Comparer au traitement d’origine")
                font.bold: true
                color: Theme.textTitle
            }
            CodeView {
                Layout.fillWidth: true
                visible: view.editable && !!view.original
                code: view.original?.formula || ""
            }
        }
    }
}
