import QtQuick
import QtQuick.Layouts
import "../../controls"
import "../../graphs"
import SCMixer.Theme

// Passe-haut d'une sortie (infra ou latéral) : réponse du HPF du 2e ordre à côté de ses réglages (StagePage).
Item {
    id: page
    StageResponse {
        id: confirmedCurve
        target: page.dspTarget
        stage: page.stage
        count: 160
        settings: [page.value, page.sampleRate]
        active: page.visible
    }
    property var dspLibrary: null
    property var dspTarget: null
    property string stage: ""
    property var client: null
    property var curves: null
    property var descriptors: ({ fields: [] })
    property var value: ({})
    property real sampleRate: 0
    property var docs: []
    property string note: ""
    property string stageName: ""
    property string stageContext: ""
    property var store: null

    readonly property var chainPreviewOverrides: {
        if (!controls.dragging || page.stageName === "")
            return {};
        var values = {};
        values[page.stageName] = controls.preview;
        return values;
    }

    StageResponse {
        id: previewCurve
        target: page.dspTarget
        stage: page.stage
        count: 160
        settings: page.sampleRate
        active: page.visible && controls.dragging
        previewOverrides: page.chainPreviewOverrides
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
                Text { text: qsTr("Contribution théorique du passe-haut"); color: Theme.textStrong; font.pixelSize: Theme.fontTitle; font.weight: Font.DemiBold }
                FrequencyGraph {
                    objectName: "graph-highpass"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    topDb: 6
                    bottomDb: -48
                    active: controls.active
                    emptyText: page.sampleRate > 0 ? "" : "Fréquence d'échantillonnage inconnue (moteur arrêté)"
                    series: {
                        var list = [{ points: confirmedCurve.rows, key: "db", color: Theme.accent, width: 2.5 }];
                        if (controls.dragging)
                            list.push({ points: previewCurve.rows, key: "db", color: Theme.preview, width: 1.5, dashed: true });
                        return list;
                    }
                    markers: [{ hz: (controls.dragging ? controls.preview : page.value).hz,
                                label: Theme.formatValue((controls.dragging ? controls.preview : page.value).hz, "Hz", 0) + (page.note ? " — " + page.note : ""),
                                color: Theme.textPrimary }]
                }
            }
        }
        StageControls {
            dspLibrary: page.dspLibrary
            id: controls
            objectName: "stage-controls"
            Layout.fillWidth: true
            hideState: true
            filter: body.filterText
            client: page.client
            dspTarget: page.dspTarget
            stage: page.stage
            value: page.value
            descriptors: page.descriptors
            docs: page.docs
        }
    }
}
