import "../dsp"
import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import SCMixer.Theme
import "Contract.js" as Contract

// Les champs et leurs conditions proviennent du catalogue. Le brouillon de glissement
// alimente uniquement les courbes d’aperçu. La valeur affichée reste celle du moteur.
// rows (page d'étape, lot 5) : un réglage par ligne, sans carte ; filter ne garde que les réglages dont
// le libellé contient le texte ; hideState retire le champ d'état quand l'en-tête de page le porte.
// En lignes, un titre de groupe est un SectionLabel (lot 3), sauf si la page pilote le repli avec toggleSection.
Rectangle {
    id: panel
    property var dspLibrary: null
    property var client: null
    property string title: ""
    property color titleColor: Theme.textStrong
    property var dspTarget: null
    property string stage: ""
    property var value: ({})
    property var descriptors: ({ fields: [] })
    property var context: ({})
    property var unavailableOptions: []
    property var docs: []
    property var appliedVariant: null
    property bool collapsible: false
    property bool expanded: true
    property var toggleSection: null
    property bool advancedOpen: false
    property bool rows: true
    property bool hideState: false
    property string filter: ""
    property var keys: []
    property var blockedFields: []
    property var dspView: stageDsp
    property bool resettable: keys.length === 0
    property string resetHint: qsTr("Réinitialiser les paramètres de cet étage")
    property alias errorText: banner.text
    default property alias actions: actionRow.data

    property var draft: ({})
    readonly property bool dragging: Object.keys(draft).length > 0
    readonly property var preview: {
        var merged = {};
        for (var k in value) merged[k] = value[k];
        for (var d in draft) merged[d] = draft[d];
        return merged;
    }
    readonly property bool active: Contract.active(descriptors, value, unavailableOptions)
    readonly property var fields: {
        const nativeFields = descriptors?.fields || [];
        const variables = (appliedVariant?.controls || []).map(c => Object.assign({}, c, {
            key: c.name, label: c.name, type: "number", variable: true,
            unit: descriptors?.implementation?.parameters?.find(p => p.name === c.name)?.unit || "",
            description: descriptors?.implementation?.parameters?.find(p => p.name === c.name)?.help
                         || qsTr("Variable de la formule de %1").arg(appliedVariant.name)
        }));
        const all = variables.concat(nativeFields);
        if (!keys || keys.length === 0)
            return all;
        var out = [];
        for (var i = 0; i < keys.length; ++i)
            for (var j = 0; j < all.length; ++j)
                if (all[j].key === keys[i])
                    out.push(all[j]);
        return out;
    }
    readonly property var stateKey: descriptors && descriptors.state ? descriptors.state.field : ""

    function applicable(f) { return Contract.applies(f, value, context); }
    function matches(f) { return filter === "" || ((f.label || "") + " " + f.key).toLowerCase().includes(filter.toLowerCase()); }
    function inBar(f) { return f.type === "boolean" || f.type === "enum" || f.type === "string"; }
    function pick(group) {
        return fields.filter(function (f) {
            return !panel.inBar(f) && (f.group || "main") === group && panel.applicable(f) && panel.matches(f);
        });
    }
    readonly property var barFields: {
        var list = fields.filter(function (f) {
            return f.key !== "inserted" && panel.inBar(f) && panel.applicable(f) && panel.matches(f)
                && !(panel.hideState && f.key === panel.stateKey);
        });
        // Le champ d'état en premier.
        return list.sort(function (a, b) {
            return (b.key === panel.stateKey) - (a.key === panel.stateKey);
        });
    }
    readonly property var mainFields: pick("main")
    readonly property var advancedFields: pick("advanced")
    readonly property int shownCount: barFields.length + mainFields.length + advancedFields.length
    // Modèles des Repeater : réassignés seulement si la liste des réglages change réellement. Chaque confirmation
    // du moteur recalcule les listes (applicable() lit `value`) ; un nouveau tableau recréait tous les
    // potentiomètres, celui qu'on glissait compris, et coupait le geste.
    function stable(previous, next) { return JSON.stringify(previous) === JSON.stringify(next) ? previous : next; }
    property var barModel: []
    property var mainModel: []
    property var advancedModel: []
    onBarFieldsChanged: barModel = stable(barModel, barFields)
    onMainFieldsChanged: mainModel = stable(mainModel, mainFields)
    onAdvancedFieldsChanged: advancedModel = stable(advancedModel, advancedFields)
    Component.onCompleted: {
        barModel = barFields;
        mainModel = mainFields;
        advancedModel = advancedFields;
    }
    function send(key, v, variable = false) {
        if (!dspTarget)
            return;
        errorText = "";
        var body = { [key]: v };
        if (variable && appliedVariant) {
            dspTarget.setVariantValues(stage, appliedVariant.id, appliedVariant.def || "", body);
            return;
        }
        if (key === stateKey && value.inserted === false && v === descriptors.state.active)
            body.inserted = true;
        dspTarget.setFields(stage, body);
    }
    function onPreview(key, on, v) {
        if (on) {
            var d = {};
            d[key] = v;
            draft = d;
        } else {
            draft = ({});
        }
    }
    function control(key) {
        var lists = [barRepeater, mainRepeater, advancedRepeater];
        for (var l = 0; l < lists.length; ++l)
            for (var i = 0; i < lists[l].count; ++i) {
                var item = lists[l].itemAt(i);
                if (item && item.key === key)
                    return item;
            }
        return null;
    }

    Connections {
        target: panel.dspTarget || null
        function onFailed(stage, message) {
            if (stage === panel.stage)
                panel.errorText = message;
        }
    }

    readonly property real inset: rows ? 0 : Theme.space3
    implicitWidth: layout.implicitWidth + 2 * inset
    implicitHeight: layout.implicitHeight + (rows ? 0 : 20)
    color: rows ? "transparent" : Theme.bgSurface
    radius: Theme.radiusCard
    border.color: rows ? "transparent" : Theme.borderStrong
    opacity: active ? 1 : 0.85

    ColumnLayout {
        id: layout
        x: panel.inset
        y: panel.rows ? 0 : 10
        width: panel.width - 2 * panel.inset
        spacing: 8

        // Barre d'étage.
        Flow {
            Layout.fillWidth: true
            spacing: 10
            Text {
                height: 24
                verticalAlignment: Text.AlignVCenter
                visible: panel.title !== "" && !panel.collapsible && !panel.rows
                text: panel.title
                color: panel.active ? panel.titleColor : Theme.textSecondary
                font.pixelSize: Theme.fontTitle
                font.weight: Font.DemiBold
            }
            SectionLabel {
                height: Theme.subtleHeight
                visible: panel.title !== "" && panel.rows && !panel.toggleSection
                text: panel.title
            }
            SectionButton {
                objectName: "toggle-stage-controls"
                visible: panel.title !== "" && panel.collapsible && (!panel.rows || !!panel.toggleSection)
                title: panel.title
                titleColor: panel.active ? panel.titleColor : Theme.textSecondary
                expanded: panel.expanded
                onClicked: {
                    if (panel.toggleSection) panel.toggleSection()
                    else panel.expanded = !panel.expanded
                }
            }
            Repeater {
                id: barRepeater
                model: panel.barModel
                delegate: ParameterControl {
                    visible: !panel.toggleSection || panel.expanded
                    required property var modelData
                    descriptor: modelData
                    row: panel.rows
                    width: panel.rows ? layout.width : implicitWidth
                    enabled: panel.enabled && !panel.blockedFields.includes(modelData.key)
                    confirmedValue: panel.value[modelData.key]
                    stageValue: panel.value
                    dspView: panel.dspView
                    activation: panel.descriptors.state || null
                    unavailable: panel.unavailableOptions
                    onEdited: function (v) { panel.send(modelData.key, v) }
                }
            }
            ActionButton {
                objectName: "button-reset"
                visible: (!panel.toggleSection || panel.expanded) && panel.resettable && !!panel.dspTarget && panel.stage !== ""
                enabled: panel.enabled
                label: "↺"
                Accessible.name: panel.resetHint
                Styled.ToolTip.visible: hovered || visualFocus
                Styled.ToolTip.text: panel.resetHint
                onClicked: { panel.errorText = ""; panel.dspTarget.resetStage(panel.stage); }
            }
            Row { id: actionRow; spacing: 6 }
            DspSheetButton {
                dspLibrary: panel.dspLibrary
                id: stageDsp
                visible: panel.dspView === stageDsp && stageDsp.available
                appliedVariant: panel.appliedVariant
                descriptors: panel.descriptors
                value: panel.value
                context: panel.context
                dspTarget: panel.dspTarget
                stage: panel.stage
                docs: panel.docs
            }
        }
        Text {
            objectName: "active-dsp-variant"
            Layout.fillWidth: true
            visible: !!panel.appliedVariant
            text: panel.appliedVariant ? qsTr("Variante appliquée · %1").arg(panel.appliedVariant.name) : ""
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            color: Theme.accent
        }
        ErrorBanner { id: banner; Layout.fillWidth: true; onDismissed: banner.text = "" }

        Flow {
            Layout.fillWidth: true
            visible: panel.expanded && panel.mainFields.length > 0
            spacing: panel.rows ? 0 : 4
            Repeater {
                id: mainRepeater
                model: panel.mainModel
                delegate: ParameterControl {
                    required property var modelData
                    descriptor: modelData
                    row: panel.rows
                    width: panel.rows ? layout.width : implicitWidth
                    dspView: panel.dspView
                    enabled: panel.enabled && !panel.blockedFields.includes(modelData.key)
                    confirmedValue: modelData.variable ? panel.appliedVariant?.values?.[modelData.key] ?? modelData["default"]
                                                       : panel.value[modelData.key]
                    stageValue: panel.value
                    onEdited: function (v) { panel.send(modelData.key, v, modelData.variable) }
                    onPreviewChanged: function (key, on, v) { if (!modelData.variable) panel.onPreview(key, on, v) }
                }
            }
        }

        SectionButton {
            objectName: "toggle-advanced"
            visible: panel.expanded && panel.advancedFields.length > 0
            title: qsTr("Réglages avancés (%1)").arg(panel.advancedFields.length)
            expanded: panel.advancedOpen
            onClicked: panel.advancedOpen = !panel.advancedOpen
        }
        Flow {
            Layout.fillWidth: true
            visible: panel.expanded && (panel.advancedOpen || panel.filter !== "")
            spacing: panel.rows ? 0 : 4
            Repeater {
                id: advancedRepeater
                model: panel.advancedModel
                delegate: ParameterControl {
                    required property var modelData
                    descriptor: modelData
                    row: panel.rows
                    width: panel.rows ? layout.width : implicitWidth
                    dspView: panel.dspView
                    enabled: panel.enabled && !panel.blockedFields.includes(modelData.key)
                    confirmedValue: panel.value[modelData.key]
                    stageValue: panel.value
                    onEdited: function (v) { panel.send(modelData.key, v) }
                    onPreviewChanged: function (key, on, v) { panel.onPreview(key, on, v) }
                }
            }
        }

    }
}
