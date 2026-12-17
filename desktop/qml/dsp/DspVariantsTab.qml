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
    property var descriptors: null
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
    readonly property var effect: descriptors?.effect
    readonly property var variants: {
        const entries = resource?.entries || []
        if (!effect) return entries.filter(v => !v.originEffectId)
        const original = {id:effect.variantId, model:"LPF", name:effect.label, formula:effect.code,
                          controls:effect.parameters.map(p => ({name:p.name, min:p.min, max:p.max, "default":p["default"]})),
                          native:true, note:effect.summary}
        return [original].concat(entries.filter(v => v.originEffectId === effect.variantId))
    }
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
    readonly property bool modified: editable && (form.nameText.trim() !== selected.name
                                                  || form.formulaText !== selected.formula || form.controlsChanged
                                                  || form.noteText !== (selected.note || ""))
    property string error: ""
    property string status: ""
    property string verifiedId: ""
    property string verifiedFormula: ""
    property var verifiedControls: []
    property var validationRequest: null
    property string applyingTo: ""
    readonly property bool formulaConfirmed: editable && verifiedId === selectedId && verifiedFormula === form.formulaText
        && form.sameControls(verifiedControls, form.controls)

    clip: true
    contentWidth: availableWidth
    ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

    function keepDraft() {
        if (modified)
            drafts.set(selectedId, { name: form.nameText, formula: form.formulaText, note: form.noteText, controls: form.controlRows });
    }

    function validateDraft() {
        validationRequest = {id: selectedId, formula: form.formulaText, controls: form.controls};
        resource.validate(selectedId, validationRequest.formula, validationRequest.controls);
    }

    function applySelection() {
        applyingTo = targetLabel;
        resource.apply(selectedId, target);
    }

    function select(id, reset = false) {
        if (id === selectedId && modified && !reset) return;
        if (selectedId !== id) keepDraft();
        selectedId = id;
        verifiedId = "";
        validationRequest = null;
        if (reset) drafts.delete(id);
        var entry = drafts.get(id) || selected;
        drafts.delete(id);
        form.nameText = entry ? entry.name : "";
        form.formulaText = entry ? entry.formula || "" : "";
        form.noteText = entry ? entry.note || "" : "";
        form.controlRows = entry?.controls || [];
        form.removeArmed = false;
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
            if (view.resource.pending) { view.error = ""; view.status = ""; view.verifiedId = ""; }
        }
        function onCompleted(action, entry) {
            switch (action) {
            case "list":
                const preferred = view.descriptors?.personalId ? {id:view.descriptors.personalId} : view.appliedVariant;
                view.select(view.selected ? view.selectedId : SheetModel.initialVariant(view.variants, preferred, view.modelId)?.id || "");
                if (view.copyOnOpen) {
                    view.copyOnOpen = false;
                    if (view.target && !view.effect && !view.descriptors?.personalId) view.resource.copyCurrent(view.target);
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
                    form.formulaText = entry.formula;
                    form.controlRows = entry.controls || [];
                    view.status = qsTr("Formule d’origine rétablie.");
                } else {
                    view.select(entry.id, true);
                    view.status = qsTr("Variante enregistrée.");
                }
                break;
            case "remove":
                view.select((view.variants[0] || {}).id || "");
                view.status = qsTr("Variante supprimée.");
                break;
            case "validate":
                if (entry.valid === true && view.validationRequest) {
                    view.verifiedFormula = view.validationRequest.formula;
                    view.verifiedControls = view.validationRequest.controls;
                    view.verifiedId = view.validationRequest.id;
                }
                else if (entry.valid !== true) view.error = qsTr("La validation n’a pas été confirmée.");
                view.validationRequest = null;
                break;
            case "apply":
                view.status = qsTr("Application confirmée par le moteur pour %1.").arg(view.applyingTo);
                break;
            }
        }
        function onFailed(message) {
            view.validationRequest = null;
            view.restoringFormula = false;
            view.error = message;
        }
    }

    GridLayout {
        id: layout
        width: view.availableWidth
        readonly property real gap: Theme.graphFramePadding
        readonly property real editMinimum: Theme.cellWidth * 2
        columns: width >= Theme.variantListWidth + Theme.variantCompareWidth + editMinimum + 2 * gap ? 3
               : width >= Theme.variantListWidth + editMinimum + gap ? 2 : 1
        columnSpacing: gap
        rowSpacing: gap
        DspVariantActions {
            editor: view
            Layout.alignment: Qt.AlignTop
            Layout.preferredWidth: layout.columns > 1 ? Theme.variantListWidth : layout.width
            Layout.fillWidth: layout.columns === 1
            Layout.minimumWidth: 0
        }
        DspVariantEditor {
            id: form
            editor: view
            Layout.alignment: Qt.AlignTop
            Layout.fillWidth: true
            Layout.minimumWidth: 0
        }
        DspVariantComparison {
            original: view.original
            compact: layout.columns < 3
            visible: !!view.selected
            Layout.alignment: Qt.AlignTop
            Layout.columnSpan: layout.columns === 2 ? 2 : 1
            Layout.preferredWidth: compact ? layout.width : Theme.variantCompareWidth
            Layout.preferredHeight: compact ? implicitHeight : Math.max(implicitHeight, view.availableHeight)
            Layout.fillWidth: compact
            Layout.minimumWidth: 0
        }
    }
}
