import QtQuick
import QtQuick.Layouts
import "../../controls"
import "../../graphs"
import SCMixer.Theme
import "../../controls/Contract.js" as Contract

// Compresseur (Compander) : courbe de transfert à côté de ses réglages (StagePage ; vertical = bande du
// multibande, graphe au-dessus, sans en-tête de page).
// Axe d'entrée : plage du seuil publiée par le catalogue ; l'axe de sortie s'étend avec le gain de sortie.
// Pendant un glissement, la courbe d'aperçu (pointillés) suit la souris.
Item {
    id: view
    StageResponse {
        id: confirmedCurve
        target: view.dspTarget
        stage: view.stage
        count: 97
        settings: [view.value, view.appliedVariant]
        active: view.visible
    }
    property var dspLibrary: null
    property var dspTarget: null
    property string stage: ""
    property var client: null
    property var curves: null
    property string title: ""
    property color titleColor: Theme.textStrong
    property var value: ({})
    property var descriptors: ({ fields: [] })
    property var docs: []
    property var appliedVariant: null
    property var unavailableOptions: []
    property bool vertical: false
    property string stageContext: ""
    property var store: null
    property alias controls: controls

    readonly property var threshold: {
        var list = descriptors && descriptors.fields ? descriptors.fields : [];
        for (var i = 0; i < list.length; ++i)
            if (list[i].key === "thresholdDb")
                return list[i];
        return ({});
    }
    readonly property real lowDb: Number(threshold.min)
    readonly property real highDb: Number(threshold.max)
    function makeup(v) { return v && v.mul > 0 ? 20 * Math.log(v.mul) / Math.LN10 : 0; }
    readonly property real topOut: highDb + Math.max(0, Math.ceil(Math.max(makeup(value), makeup(controls.preview)) / 6) * 6)
    function curve(v) { return curves && v ? curves.evaluate("compressorCurve", [v, lowDb, highDb, 97]) : []; }

    implicitWidth: body.implicitWidth
    implicitHeight: body.implicitHeight

    readonly property alias stageDsp: body.dsp
    StagePage {
        id: body
        anchors.fill: parent
        embedded: view.vertical
        title: view.title
        context: view.stageContext
        descriptors: view.descriptors
        value: view.value
        unavailable: view.unavailableOptions
        dspTarget: view.dspTarget
        stage: view.stage
        dsp: controls.dspView
        store: view.store
        sections: [controls]
        graph: TransferGraph {
            id: graph
            objectName: "graph-transfer"
            anchors.fill: parent
            emptyText: view.appliedVariant ? qsTr("Courbe de transfert indisponible pour %1").arg(view.appliedVariant.name) : ""
            lowIn: view.lowDb
            highIn: view.highDb
            lowOut: view.lowDb
            highOut: view.topOut
            active: controls.active
            series: {
                if (view.appliedVariant)
                    return [];
                var list = [{ points: confirmedCurve.rows, xKey: "inDb", yKey: "outDb", color: Theme.dynamics, width: 2.5 }];
                if (controls.dragging)
                    list.push({ points: view.curve(controls.preview), xKey: "inDb", yKey: "outDb", color: Theme.preview, width: 1.5, dashed: true });
                return list;
            }
            thresholds: {
                if (view.appliedVariant)
                    return [];
                var list = [{ value: view.value.thresholdDb, label: "seuil " + Theme.decimal(view.value.thresholdDb, 1) + " dB", color: Theme.textPrimary }];
                if (controls.dragging && controls.preview.thresholdDb !== view.value.thresholdDb)
                    list.push({ value: controls.preview.thresholdDb, label: "aperçu", color: Theme.preview });
                return list;
            }
        }
        StageControls {
            dspLibrary: view.dspLibrary
            id: controls
            Layout.fillWidth: true
            client: view.client
            title: view.vertical ? view.title : ""
            hideState: !view.vertical
            filter: body.filterText
            titleColor: view.titleColor
            dspTarget: view.dspTarget
            stage: view.stage
            value: view.value
            descriptors: view.descriptors
            docs: view.docs
            appliedVariant: view.appliedVariant
            unavailableOptions: view.unavailableOptions
        }
    }
}
