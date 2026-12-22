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
    property bool resettable: true
    property string stageContext: ""
    property var store: null
    property alias controls: controls

    implicitWidth: body.implicitWidth
    implicitHeight: body.implicitHeight

    readonly property alias stageDsp: body.dsp
    StagePage {
        id: body
        anchors.fill: parent
        embedded: view.vertical
        resettable: view.resettable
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
        graph: CompressorGraph {
            id: graph
            objectName: "graph-transfer"
            anchors.fill: parent
            editor: controls
            curves: view.curves
            confirmed: confirmedCurve.rows
        }
        StageControls {
            dspLibrary: view.dspLibrary
            id: controls
            Layout.fillWidth: true
            client: view.client
            title: view.vertical ? view.title : ""
            hideState: !view.vertical
            resettable: view.resettable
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
