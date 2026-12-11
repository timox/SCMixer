import QtQuick
import QtQuick.Layouts
import "../../controls"
import "../../graphs"
import "../../controls/Contract.js" as Contract
import SCMixer.Theme

// Commandes de coupure et contributions au graphe commun de l’égaliseur de source.
Item {
    id: page
    function settingsForStage(stage) { return stage === hpControls.stage ? hpControls : stage === lpControls.stage ? lpControls : null }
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
    property string filter: ""
    readonly property var sections: [hpControls, lpControls]

    function filterKey(kind) {
        const stages = parameters.source || {};
        return Object.keys(stages).find(key => stages[key].ui?.filter === kind) || "";
    }
    readonly property string highStage: filterKey("highpass")
    readonly property string lowStage: filterKey("lowpass")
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
        settings: [page.hp, page.lp, page.processing.eq?.bypass, page.variants, page.parameters, page.sampleRate]
        active: page.visible
    }
    StageResponse {
        id: previewCurve
        target: page.dspTarget
        stage: "filters"
        count: 160
        settings: page.sampleRate
        active: page.visible && page.dragging
        previewOverrides: page.chainPreviewOverrides
    }
    readonly property var rows: confirmedCurve.rows
    readonly property string notice: {
        if (!rows.length) return confirmedCurve.error;
        const unknown = [], estimates = [];
        for (const [key, settings, gain] of [[highStage, hp, "hpDb"], [lowStage, lp, "lpDb"]]) {
            if (!settings.enabled || settings.inserted === false) continue;
            const model = Contract.synthDef(Contract.stage(parameters, "source", key), settings.model);
            if (!Number.isFinite(rows[0][gain])) unknown.push(variants[key]?.name || settings.model);
            else if (model?.response?.approximate) estimates.push(settings.model);
        }
        if (unknown.length) return qsTr("Réponse indisponible pour %1").arg(unknown.join(", "));
        if (estimates.length) return qsTr("Réponse estimée pour %1").arg(estimates.join(", "));
        return "";
    }
    readonly property var lpModel: Contract.synthDef(Contract.stage(parameters, "source", lowStage), lp.model)
    readonly property var markers: {
        const list = [];
        for (const [marks, draft] of [[confirmedCurve.markers, false], [previewCurve.markers, true]]) {
            for (const mark of marks) {
                const hp = mark.key === highStage;
                const controls = hp ? hpControls : lpControls;
                if (!controls.active || (draft && !controls.dragging)) continue;
                const name = hp ? "HP" : "LP";
                const hz = Theme.formatValue(mark.hz, "Hz", 0);
                list.push({hz: mark.hz, label: draft ? qsTr("aperçu %1 %2").arg(name).arg(hz) : name + " " + hz,
                           color: draft ? Theme.preview : hp ? Theme.bandLow : Theme.bandHigh});
            }
        }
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
            text: page.notice
            wrapMode: Text.Wrap
            color: Theme.textSecondary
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
                filter: page.filter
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
                filter: page.filter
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
