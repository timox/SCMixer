import QtQuick
import QtQuick.Layouts
import "../../controls"
import "../../graphs"
import SCMixer.Theme

// Compresseur multibande d'une source (StagePage) : à gauche, réponse de la répartition (une couleur par bande,
// somme en trait fin) ; à droite, les réglages de la répartition puis un groupe par bande avec sa courbe de transfert
// au-dessus de ses réglages. Une bande contournée est grisée.
Item {
    id: page
    StageResponse {
        id: confirmedCurve
        target: page.dspTarget
        stage: page.stage
        count: 160
        settings: [page.value.crossover, page.sampleRate]
        active: page.visible && !page.insertedStep
    }
    required property string stage
    property var dspLibrary: null
    property var dspTarget: null
    property var client: null
    property var curves: null
    property var parameters: ({})
    property var processing: ({})
    property real sampleRate: 0
    property var docs: []
    property bool crossoverExpanded: true
    property bool insertedStep: false
    property string stageTitle: ""
    property string stageContext: ""
    property var store: null

    readonly property var stages: parameters.source ? parameters.source[stage] : ({})
    readonly property var value: processing[stage] || ({})
    readonly property var chainPreviewOverrides: crossover.dragging ? ({ [stage]: { crossover: crossover.preview } }) : ({})
    readonly property var bands: [
        { band: "low", color: Theme.bandLow },
        { band: "mid", color: Theme.bandMid },
        { band: "high", color: Theme.bandHigh }
    ]
    StageResponse {
        id: previewCurve
        target: page.dspTarget
        stage: page.stage
        count: 160
        settings: page.sampleRate
        active: page.visible && !page.insertedStep && crossover.dragging
        previewOverrides: page.chainPreviewOverrides
    }

    function crossoverRows(settings, fallback) {
        if (!insertedStep)
            return fallback;
        return curves && settings && sampleRate > 0
            ? (curves.evaluate("crossoverResponse", [settings, sampleRate, 160]) ?? []) : [];
    }

    function bandActive(band) { return value[band] ? !value[band].bypass : false; }

    readonly property var sections: {
        const list = [crossover];
        for (let i = 0; i < bandRepeater.count; ++i)
            list.push(bandRepeater.itemAt(i)?.controls);
        return list;
    }

    implicitHeight: body.implicitHeight

    readonly property alias stageDsp: body.dsp
    StagePage {
        id: body
        anchors.fill: parent
        title: page.stageTitle
        context: page.stageContext
        dspTarget: page.dspTarget
        stage: page.stage
        resettable: !page.insertedStep
        dsp: crossover.dspView
        store: page.store
        sections: page.sections
        graph: Rectangle {
            anchors.fill: parent
            color: Theme.bgSurface; radius: Theme.radiusCard; border.color: Theme.borderStrong
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Theme.space3
                Text { text: qsTr("Contributions théoriques des bandes et somme"); color: Theme.textStrong; font.pixelSize: Theme.fontTitle; font.weight: Font.DemiBold }
                FrequencyGraph {
                    objectName: "graph-crossover"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    topDb: 6
                    bottomDb: -48
                    emptyText: page.sampleRate > 0 ? "" : "Fréquence d'échantillonnage inconnue (moteur arrêté)"
                    series: {
                        var confirmed = page.crossoverRows(page.value.crossover, confirmedCurve.rows);
                        var list = [
                            { points: confirmed, key: "low", color: Theme.bandLow, width: page.bandActive("low") ? 2 : 1 },
                            { points: confirmed, key: "mid", color: Theme.bandMid, width: page.bandActive("mid") ? 2 : 1 },
                            { points: confirmed, key: "high", color: Theme.bandHigh, width: page.bandActive("high") ? 2 : 1 },
                            { points: confirmed, key: "sum", color: Theme.textSecondary, width: 1 }
                        ];
                        if (crossover.dragging) {
                            var p = page.crossoverRows(crossover.preview, previewCurve.rows);
                            list.push({ points: p, key: "low", color: Theme.preview, width: 1, dashed: true });
                            list.push({ points: p, key: "mid", color: Theme.preview, width: 1, dashed: true });
                            list.push({ points: p, key: "high", color: Theme.preview, width: 1, dashed: true });
                        }
                        return list;
                    }
                    markers: {
                        var c = crossover.dragging ? crossover.preview : page.value.crossover;
                        if (!c)
                            return [];
                        return [{ hz: c.lowMidFreq, label: Theme.formatValue(c.lowMidFreq, "Hz", 0), color: Theme.textPrimary },
                                { hz: c.midHighFreq, label: Theme.formatValue(c.midHighFreq, "Hz", 0), color: Theme.textPrimary }];
                    }
                }
            }
        }
        SectionButton {
            objectName: "toggle-crossover"
            Layout.fillWidth: true
            title: page.stages.crossover ? page.stages.crossover.label : ""
            expanded: page.crossoverExpanded
            onClicked: page.crossoverExpanded = !page.crossoverExpanded
        }
        ColumnLayout {
            objectName: "crossover-section"
            Layout.fillWidth: true
            visible: page.crossoverExpanded
            StageControls {
                dspLibrary: page.dspLibrary
                id: crossover
                objectName: "panel-crossover"
                Layout.fillWidth: true
                client: page.client
                resettable: !page.insertedStep
                dspTarget: page.dspTarget
                stage: page.stage + "/crossover"
                value: page.value.crossover || ({})
                descriptors: page.stages.crossover || ({ fields: [] })
                docs: page.docs
                filter: body.filterText
            }
        }
        ColumnLayout {
            objectName: "compressor-sections"
            Layout.fillWidth: true
            spacing: Theme.space3
            Repeater {
                id: bandRepeater
                model: page.bands
                delegate: ColumnLayout {
                    id: bandPanel
                    required property var modelData
                    property bool expanded: true
                    readonly property alias controls: bandView.controls
                    Layout.fillWidth: true
                    SectionButton {
                        objectName: "toggle-band-" + bandPanel.modelData.band
                        Layout.fillWidth: true
                        title: page.stages[bandPanel.modelData.band] ? page.stages[bandPanel.modelData.band].label : ""
                        titleColor: bandPanel.modelData.color
                        expanded: bandPanel.expanded
                        onClicked: bandPanel.expanded = !bandPanel.expanded
                    }
                    CompressorView {
                        id: bandView
                        dspLibrary: page.dspLibrary
                        objectName: "band-" + bandPanel.modelData.band
                        Layout.fillWidth: true
                        visible: bandPanel.expanded
                        vertical: true
                        resettable: !page.insertedStep
                        client: page.client
                        curves: page.curves
                        dspTarget: page.dspTarget
                        stage: page.stage + "/" + bandPanel.modelData.band
                        value: page.value[bandPanel.modelData.band] || ({})
                        descriptors: page.stages[bandPanel.modelData.band] || ({ fields: [] })
                        Binding { target: bandView.controls; property: "filter"; value: body.filterText }
                    }
                }
            }
        }
    }
}
