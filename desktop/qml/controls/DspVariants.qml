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
    required property string target
    required property string targetLabel
    property string modelId: ""
    property var appliedVariant: null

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

    function initialSelection() {
        return variants.find(function (entry) { return view.appliedVariant && entry.id === view.appliedVariant.id; })
            || variants.find(function (entry) { return entry.native && entry.model === view.modelId; })
            || variants[0];
    }

    Component.onCompleted: {
        resource = library.variants(scope, stage, target, view);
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
                view.select(view.selected ? view.selectedId : (view.initialSelection() || {}).id || "");
                if (view.copyOnOpen) {
                    view.copyOnOpen = false;
                    view.resource.copyCurrent();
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
                if (entry.valid === true) view.status = qsTr("Syntaxe validée.");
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

    ColumnLayout {
        width: view.availableWidth
        spacing: 8
        Text {
            objectName: "dsp-variant-error"
            Layout.fillWidth: true
            visible: text !== ""
            text: view.error
            textFormat: Text.PlainText
            color: Theme.warn
            wrapMode: Text.Wrap
        }
        Text {
            Layout.fillWidth: true
            visible: text !== ""
            text: !view.connected ? qsTr("API indisponible.") : view.resource.pending ? qsTr("En attente du moteur…") : view.status
            color: Theme.dim
            wrapMode: Text.Wrap
        }
        Text {
            Layout.fillWidth: true
            visible: view.modified
            text: qsTr("Enregistrez le brouillon avant d’appliquer la variante.")
            color: Theme.dim
            wrapMode: Text.Wrap
        }
        Button {
            visible: view.variants.length === 0 && view.idle
            text: qsTr("Recharger les variantes")
            onClicked: view.resource.refresh()
        }
        Styled.ComboBox {
            id: picker
            objectName: "dsp-variant-picker"
            Layout.fillWidth: true
            model: view.variants
            textRole: "name"
            valueRole: "id"
            currentIndex: view.variants.findIndex(function (entry) { return entry.id === view.selectedId; })
            enabled: view.idle && count > 0
            Accessible.name: qsTr("Variante DSP")
            onActivated: function (index) { view.select(valueAt(index)); }
        }
        Text {
            Layout.fillWidth: true
            visible: !!view.selected
            text: view.selected ? (view.selected.native ? qsTr("Définition d’origine") : qsTr("Variante personnelle"))
                                + (view.selected.def ? " · " + view.selected.def : "") : ""
            textFormat: Text.PlainText
            color: Theme.dim
            wrapMode: Text.Wrap
        }
        Flow {
            Layout.fillWidth: true
            spacing: 6
            Button {
                objectName: "dsp-variant-copy-current"
                text: qsTr("Copier le traitement actif")
                enabled: view.idle
                onClicked: view.resource.copyCurrent()
            }
            Button {
                objectName: "dsp-variant-copy-native"
                text: qsTr("Dupliquer cette définition")
                enabled: view.idle && !!view.selected
                onClicked: view.resource.duplicate(view.selectedId)
            }
            Button {
                objectName: "dsp-variant-apply"
                text: qsTr("Appliquer à %1").arg(view.targetLabel)
                enabled: view.idle && !!view.selected && !view.modified
                onClicked: view.resource.apply(view.selectedId)
            }
        }
        Label {
            visible: !!view.selected
            text: qsTr("Nom")
        }
        Styled.TextField {
            id: nameField
            objectName: "dsp-variant-name"
            visible: !!view.selected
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
        TextArea {
            id: formulaField
            objectName: "dsp-variant-formula"
            visible: !!view.selected
            Layout.fillWidth: true
            Layout.minimumHeight: 100
            readOnly: !view.editable || !view.idle
            color: Theme.text
            font.family: "Consolas"
            textFormat: TextEdit.PlainText
            wrapMode: TextEdit.WrapAnywhere
            Accessible.name: qsTr("Formule de la variante")
            background: Rectangle { color: Theme.bg; radius: Theme.radiusMd; border.color: Theme.line }
        }
        Label {
            visible: !!view.selected
            text: qsTr("Note associée à la variante")
        }
        TextArea {
            id: noteField
            objectName: "dsp-variant-note"
            visible: !!view.selected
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
            Layout.fillWidth: true
            visible: !!view.selected
            spacing: 6
            Button {
                objectName: "dsp-variant-validate"
                text: qsTr("Tester la syntaxe")
                enabled: view.editable && view.idle && formulaField.text.trim() !== ""
                onClicked: view.resource.validate(view.selectedId, formulaField.text)
            }
            Button {
                objectName: "dsp-variant-save"
                text: qsTr("Enregistrer les modifications")
                enabled: view.modified && view.idle && nameField.text.trim() !== "" && formulaField.text.trim() !== ""
                onClicked: {
                    var changes = { name: nameField.text.trim(), note: noteField.text };
                    if (formulaField.text !== view.selected.formula)
                        changes.formula = formulaField.text;
                    view.resource.save(view.selectedId, changes);
                }
            }
            Button {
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
                confirmText: qsTr("Confirmer la suppression")
                enabled: view.editable && view.idle
                onConfirmed: view.resource.remove(view.selectedId)
            }
        }
    }
}
