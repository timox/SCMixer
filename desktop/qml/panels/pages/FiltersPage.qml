import QtQuick
import QtQuick.Layouts
import "../../controls"
import "../../graphs"
import "../../graphs/ChainResponse.js" as ChainResponse
import "../../controls/Contract.js" as Contract
import SCMixer.Theme

// Commandes de coupure et contributions au graphe commun de l’égaliseur de source.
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
        stage: "filters"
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

    readonly property var markers: {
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
        GridLayout {
            columns: width < 500 ? 1 : 2
            Layout.fillWidth: true
            columnSpacing: 10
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
