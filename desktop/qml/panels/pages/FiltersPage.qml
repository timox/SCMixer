import QtQuick
import QtQuick.Layouts
import "../../controls"
import "../../graphs"
import "../../controls/Contract.js" as Contract
import SCMixer.Theme

// Les deux filtres partagent le rendu, chacun a ses commandes et sa propre contribution.
Item {
    id: page
    required property string stage
    property string stageContext: ""
    property var store: null
    property var dspLibrary: null
    property var dspTarget: null
    property var client: null
    property var descriptors: ({fields: []})
    property var value: ({})
    property var variant: null
    property var context: ({})
    property real sampleRate: 0
    property var docs: []
    readonly property bool highPass: descriptors.ui?.filter === "highpass"
    readonly property string gain: highPass ? "hpDb" : "lpDb"
    readonly property var model: Contract.synthDef(descriptors, value.model)
    readonly property var chainPreviewOverrides: controls.dragging ? ({ [stage]: controls.preview }) : ({})
    onStageChanged: {
        controls.draft = {};
        body.showTab(0);
    }
    StageResponse {
        id: confirmedCurve
        target: page.dspTarget
        stage: "filters"
        count: 160
        settings: [page.stage, page.value, page.variant, page.descriptors, page.sampleRate]
        active: page.visible
    }
    StageResponse {
        id: previewCurve
        target: page.dspTarget
        stage: "filters"
        count: 160
        settings: page.sampleRate
        active: page.visible && controls.dragging
        previewOverrides: page.chainPreviewOverrides
    }
    readonly property var rows: confirmedCurve.rows
    readonly property string notice: {
        if (!rows.length) return confirmedCurve.error;
        if (!value.enabled || value.inserted === false) return "";
        if (!Number.isFinite(rows[0][gain])) return qsTr("Réponse indisponible pour %1").arg(variant?.name || value.model);
        if (model?.response?.approximate) return qsTr("Réponse estimée pour %1").arg(value.model);
        return "";
    }
    readonly property var markers: {
        const list = [];
        for (const [marks, draft] of [[confirmedCurve.markers, false], [previewCurve.markers, true]]) {
            for (const mark of marks) {
                if (mark.key !== page.stage || !controls.active || (draft && !controls.dragging)) continue;
                const name = page.highPass ? "HP" : "LP";
                const hz = Theme.formatValue(mark.hz, "Hz", 0);
                list.push({hz: mark.hz, label: draft ? qsTr("aperçu %1 %2").arg(name).arg(hz) : name + " " + hz,
                           color: draft ? Theme.preview : page.highPass ? Theme.bandLow : Theme.bandHigh});
            }
        }
        return list;
    }
    implicitHeight: body.implicitHeight
    readonly property alias stageDsp: body.dsp
    StagePage {
        id: body
        anchors.fill: parent
        title: page.descriptors.label || ""
        context: page.stageContext
        descriptors: page.descriptors
        value: page.value
        dspTarget: page.dspTarget
        stage: page.stage
        dsp: controls.dspView
        store: page.store
        sections: [controls]
        graph: Rectangle {
            anchors.fill: parent
            color: Theme.bgSurface; radius: Theme.radiusCard; border.color: Theme.borderStrong
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Theme.space3
                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        Layout.fillWidth: true
                        text: page.highPass ? qsTr("Passe-haut · atténue les graves") : qsTr("Passe-bas · atténue les aigus")
                        wrapMode: Text.Wrap
                        color: Theme.textStrong
                        font.pixelSize: Theme.fontTitle
                        font.weight: Font.DemiBold
                    }
                    Badge { text: qsTr("Théorique") }
                }
                Text {
                    objectName: "filter-curve-state"
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: page.value.inserted === false ? qsTr("Non inséré") :
                          !page.value.enabled ? qsTr("Contourné · signal inchangé") :
                          !Number.isFinite(page.rows[0]?.[page.gain]) ? qsTr("Calcul indisponible") :
                          qsTr("Courbe calculée")
                    color: Theme.textSecondary
                }
                FrequencyGraph {
                    objectName: "graph-filter"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    topDb: 6
                    bottomDb: -48
                    active: controls.active
                    markers: page.markers
                    series: {
                        const lines = [];
                        if (Number.isFinite(page.rows[0]?.[page.gain]))
                            lines.push({ points: page.rows, key: page.gain, color: Theme.accent, width: 2.5 });
                        if (controls.dragging && Number.isFinite(previewCurve.rows[0]?.[page.gain]))
                            lines.push({ points: previewCurve.rows, key: page.gain, color: Theme.preview, width: 1.5, dashed: true });
                        return lines;
                    }
                }
                Text {
                    objectName: "filters-response-notice"
                    Layout.fillWidth: true
                    text: page.notice || qsTr("Contribution théorique de ce filtre seul.")
                    wrapMode: Text.Wrap
                    color: Theme.textSecondary
                    font.pixelSize: Theme.fontSmall
                }
            }
        }
        StageControls {
            id: controls
            objectName: "panel-" + page.stage
            Layout.fillWidth: true
            hideState: true
            filter: body.filterText
            client: page.client
            dspTarget: page.dspTarget
            dspLibrary: page.dspLibrary
            stage: page.stage
            value: page.value
            descriptors: page.descriptors
            appliedVariant: page.variant
            context: page.context
            docs: page.docs
            ActionButton {
                label: qsTr("Réinitialiser l’état du filtre")
                visible: !page.highPass && !!page.model?.actions?.includes("reset")
                onClicked: page.dspTarget?.resetLowPassState()
            }
        }
    }
}
