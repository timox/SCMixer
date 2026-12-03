import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import SCMixer.Theme
import "Contract.js" as Contract

// Réglages d'un étage de traitement (route PATCH `path`), construits depuis le catalogue de l'API :
// - barre d'étage : titre, champ d'état (state du catalogue), modèles et autres booléens, actions
//   (enfants du composant) et liens vers l'aide des UGens utilisés (`docs`, fournis par processing-graph) ;
// - réglages principaux (group main), puis « Avancé » replié (group advanced) ;
// - les champs non applicables (appliesTo : largeur, modèle) sont masqués.
// `keys` (facultatif) restreint l'affichage à ces champs, dans cet ordre (colonnes d'un même étage).
// « Réinitialiser » (POST `path`/reset) rétablit les défauts de tout l'étage : présent par défaut
// seulement quand l'étage est affiché en entier (`resettable`).
// Une modification envoie l'objet complet de l'étage ; l'affichage suit `value` (état confirmé).
// Pendant un glissement, `preview` vaut `value` avec la position en cours : les graphes en tracent un
// aperçu, rien n'est écrit dans le magasin ni envoyé en plus.
Rectangle {
    id: panel
    property var client: null
    property string title: ""
    property color titleColor: Theme.title
    property var dspTarget: ({})
    property string stage: ""
    property string path: ""
    property var value: ({})
    property var descriptors: ({ fields: [] })
    property var context: ({})
    property var unavailableOptions: []
    property var docs: []
    property var appliedVariant: null
    property bool dense: false
    property bool collapsible: false
    property bool expanded: true
    property bool advancedOpen: false
    property var keys: []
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
        var all = descriptors && descriptors.fields ? descriptors.fields : [];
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
    function inBar(f) { return f.type === "boolean" || f.type === "enum" || f.type === "string"; }
    function pick(group) {
        return fields.filter(function (f) {
            return !panel.inBar(f) && (f.group || "main") === group && panel.applicable(f);
        });
    }
    readonly property var barFields: {
        var list = fields.filter(function (f) { return f.key !== "inserted" && panel.inBar(f) && panel.applicable(f); });
        // Le champ d'état en premier.
        return list.sort(function (a, b) {
            return (b.key === panel.stateKey) - (a.key === panel.stateKey);
        });
    }
    readonly property var mainFields: pick("main")
    readonly property var advancedFields: pick("advanced")
    function send(key, v) {
        if (!client)
            return;
        errorText = "";
        var body = { [key]: v };
        if (key === stateKey && value.inserted === false && v === descriptors.state.active)
            body.inserted = true;
        client.patchStage(path, body);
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
        target: panel.client
        ignoreUnknownSignals: true
        function onRequestFailed(method, path, code, message) {
            if (path === panel.path || path === panel.path + "/reset")
                panel.errorText = message;
        }
    }

    implicitWidth: layout.implicitWidth + 24
    implicitHeight: layout.implicitHeight + 20
    color: Theme.panel
    radius: Theme.radiusXl
    border.color: Theme.line
    opacity: active ? 1 : 0.85

    ColumnLayout {
        id: layout
        x: 12
        y: 10
        width: panel.width - 24
        spacing: 8

        // Barre d'étage.
        Flow {
            Layout.fillWidth: true
            spacing: 10
            Text {
                height: 24
                verticalAlignment: Text.AlignVCenter
                visible: panel.title !== "" && !panel.collapsible
                text: panel.title
                color: panel.active ? panel.titleColor : Theme.dim
                font.pixelSize: Theme.fontTitle
                font.bold: true
            }
            SectionButton {
                objectName: "toggle-stage-controls"
                visible: panel.title !== "" && panel.collapsible
                title: panel.title
                titleColor: panel.active ? panel.titleColor : Theme.dim
                expanded: panel.expanded
                onClicked: panel.expanded = !panel.expanded
            }
            Repeater {
                id: barRepeater
                model: panel.barFields
                delegate: ParameterControl {
                    required property var modelData
                    descriptor: modelData
                    enabled: panel.enabled
                    confirmedValue: panel.value[modelData.key]
                    stageValue: panel.value
                    activation: panel.descriptors.state || null
                    unavailable: panel.unavailableOptions
                    onEdited: function (v) { panel.send(modelData.key, v) }
                }
            }
            ActionButton {
                objectName: "button-reset"
                visible: panel.resettable && panel.path !== ""
                enabled: panel.enabled
                label: "↺"
                Accessible.name: panel.resetHint
                Styled.ToolTip.visible: hovered || visualFocus
                Styled.ToolTip.text: panel.resetHint
                onClicked: { panel.errorText = ""; panel.client.post(panel.path + "/reset"); }
            }
            Row { id: actionRow; spacing: 6 }
            DspImplementation {
                id: stageDsp
                visible: panel.dspView === stageDsp && stageDsp.available
                client: panel.client
                appliedVariant: panel.appliedVariant
                descriptors: panel.descriptors
                value: panel.value
                context: panel.context
                dspTarget: panel.dspTarget
                stage: panel.stage
                docs: panel.docs
                apiBase: panel.client && panel.client.baseUrl ? String(panel.client.baseUrl) : ""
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
            spacing: 4
            Repeater {
                id: mainRepeater
                model: panel.mainFields
                delegate: ParameterControl {
                    required property var modelData
                    descriptor: modelData
                    dense: panel.dense
                    dspView: panel.dspView
                    enabled: panel.enabled
                    confirmedValue: panel.value[modelData.key]
                    stageValue: panel.value
                    onEdited: function (v) { panel.send(modelData.key, v) }
                    onPreviewChanged: function (key, on, v) { panel.onPreview(key, on, v) }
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
            visible: panel.expanded && panel.advancedOpen
            spacing: 4
            Repeater {
                id: advancedRepeater
                model: panel.advancedFields
                delegate: ParameterControl {
                    required property var modelData
                    descriptor: modelData
                    dense: true
                    dspView: panel.dspView
                    enabled: panel.enabled
                    confirmedValue: panel.value[modelData.key]
                    stageValue: panel.value
                    onEdited: function (v) { panel.send(modelData.key, v) }
                    onPreviewChanged: function (key, on, v) { panel.onPreview(key, on, v) }
                }
            }
        }

    }
}
