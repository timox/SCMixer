import QtQuick
import QtQuick.Layouts
import "../../controls"
import "../../graphs"
import "../../graphs/ChainResponse.js" as ChainResponse
import "../../controls/Contract.js" as Contract
import SCMixer.Theme

// Passe-haut et passe-bas d'une source : réponse combinée (trait épais) et réponses de chaque filtre
// (traits fins), fréquences de coupure en Hz ; réglages HP sous la moitié gauche, LP sous la droite.
Item {
    id: page
    property var dspLibrary: null
    property var dspTarget: null
    property var client: null
    property var curves: null
    property var parameters: ({})
    property var processing: ({})
    property var variants: ({})
    property var context: ({})
    property real sampleRate: 0
    property var docsOf: function (stage) { return []; }

    readonly property string highStage: ChainResponse.stageFor(parameters.source, "filter", "highpass")
    readonly property string lowStage: ChainResponse.stageFor(parameters.source, "filter", "lowpass")
    readonly property var hp: processing[highStage] || ({})
    readonly property var lp: processing[lowStage] || ({})
    readonly property bool dragging: hpControls.dragging || lpControls.dragging
    readonly property var chainPreviewOverrides: dragging ? ({ [highStage]: hpControls.dragging ? hpControls.preview : hp,
                                                               [lowStage]: lpControls.dragging ? lpControls.preview : lp }) : ({})
    StageResponse {
        id: confirmedCurve
        target: page.dspTarget
        stage: page.parameters.source?.[page.highStage]?.ui?.group || ""
        count: 160
        settings: [page.hp, page.lp, page.variants, page.parameters, page.sampleRate]
        active: page.visible
    }
    readonly property var confirmed: ChainResponse.sourceFilters(parameters, hp, lp, null, sampleRate, 160, variants, confirmedCurve.rows)
    readonly property var preview: dragging ? response(chainPreviewOverrides[highStage], chainPreviewOverrides[lowStage]) : null
    readonly property var lpModel: Contract.synthDef(Contract.stage(parameters, "source", lowStage), lp.model)
    function response(highPass, lowPass) {
        return ChainResponse.sourceFilters(parameters, highPass, lowPass, curves, sampleRate, 160, variants);
    }
    function appendCutoff(markers, name, stage, color, previewMarker) {
        var cutoff = page.curves.evaluate("cutoffHz", [stage]);
        if (Number.isFinite(cutoff)) {
            var value = Theme.formatValue(cutoff, "Hz", 0);
            markers.push({ hz: cutoff, label: previewMarker ? qsTr("aperçu %1 %2").arg(name).arg(value)
                                                           : qsTr("%1 %2").arg(name).arg(value), color: color });
        }
    }

    implicitHeight: filtersLayout.implicitHeight

    ColumnLayout {
        id: filtersLayout
        anchors.fill: parent
        spacing: 10
        Text {
            objectName: "filters-response-notice"
            Layout.fillWidth: true
            visible: text !== ""
            text: ChainResponse.filterNotice(page.confirmed)
            wrapMode: Text.Wrap
            color: Theme.dim
            font.pixelSize: Theme.fontSmall
        }
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 220
            color: Theme.panel; radius: Theme.radiusXl; border.color: Theme.line
            FrequencyGraph {
                id: graph
                objectName: "graph-filters"
                anchors.fill: parent
                anchors.margins: 8
                topDb: 12
                bottomDb: -48
                active: hpControls.active || lpControls.active
                emptyText: page.sampleRate > 0 ? "" : qsTr("Fréquence d’échantillonnage inconnue (moteur arrêté)")
                series: {
                    var list = [];
                    var rows = page.confirmed.rows;
                    if (rows.length === 0)
                        return list;
                    if (typeof rows[0].hpDb === "number")
                        list.push({ points: rows, key: "hpDb", color: Theme.bandLow, width: 1 });
                    if (typeof rows[0].lpDb === "number")
                        list.push({ points: rows, key: "lpDb", color: Theme.bandHigh, width: 1 });
                    if (typeof rows[0].db === "number")
                        list.push({ points: rows, key: "db", color: Theme.accent, width: 2.5 });
                    if (page.preview && page.preview.rows.length > 0 && typeof page.preview.rows[0].db === "number")
                        list.push({ points: page.preview.rows, key: "db", color: Theme.preview, width: 1.5, dashed: true });
                    return list;
                }
                markers: {
                    var list = [];
                    if (!page.curves)
                        return list;
                    if (hpControls.active && page.hp.enabled !== undefined)
                        page.appendCutoff(list, "HP", page.confirmed.hp, Theme.bandLow, false);
                    if (lpControls.active && page.lp.enabled !== undefined)
                        page.appendCutoff(list, "LP", page.confirmed.lp, Theme.bandHigh, false);
                    if (hpControls.dragging && page.preview)
                        page.appendCutoff(list, "HP", page.preview.hp, Theme.preview, true);
                    if (lpControls.dragging && page.preview)
                        page.appendCutoff(list, "LP", page.preview.lp, Theme.preview, true);
                    return list;
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            StageControls {
                dspLibrary: page.dspLibrary
                id: hpControls
                objectName: "panel-hp"
                collapsible: true
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.alignment: Qt.AlignTop
                client: page.client
                title: descriptors.label || ""
                titleColor: Theme.bandLow
                dspTarget: page.dspTarget
                stage: page.highStage
                value: page.hp
                descriptors: page.parameters.source?.[page.highStage] || ({fields: []})
                appliedVariant: page.variants[page.highStage] || null
                context: page.context
                docs: page.docsOf(page.highStage)
            }
            StageControls {
                dspLibrary: page.dspLibrary
                id: lpControls
                objectName: "panel-lp"
                collapsible: true
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.alignment: Qt.AlignTop
                client: page.client
                title: descriptors.label || ""
                titleColor: Theme.bandHigh
                dspTarget: page.dspTarget
                stage: page.lowStage
                value: page.lp
                descriptors: page.parameters.source?.[page.lowStage] || ({fields: []})
                appliedVariant: page.variants[page.lowStage] || null
                context: page.context
                docs: page.docsOf(page.lowStage)
                ActionButton {
                    label: "Réinitialiser l'état du filtre"
                    visible: !!page.lpModel && (page.lpModel.actions || []).indexOf("reset") >= 0
                    onClicked: page.dspTarget?.resetLowPassState()
                }
            }
        }
    }
}
