import QtQuick
import QtQuick.Layouts
import "../../controls"
import "../../graphs"
import SCMixer.Theme
import "../../controls/Contract.js" as Contract

// Étage sans courbe de fréquence (StagePage) : indicateur graphique à gauche s'il existe, réglages à droite.
// indicator "none" : réglages seuls (les vumètres sont dans la gouttière de l'espace de travail) ;
// "stereo" : position stéréo (balance, écartement en mode Splay, niveau).
// Les positions sont calculées sur les bornes publiées par le catalogue.
Item {
    id: page
    property var dspLibrary: null
    property var dspTarget: null
    property string stage: ""
    property var client: null
    property var descriptors: ({ fields: [] })
    property var value: ({})
    property var context: ({})
    property var docs: []
    property string indicator: "none"
    property string stageContext: ""
    property var store: null

    function field(key) {
        var list = descriptors && descriptors.fields ? descriptors.fields : [];
        for (var i = 0; i < list.length; ++i)
            if (list[i].key === key)
                return list[i];
        return null;
    }
    // Position 0..1 d'une valeur sur la plage du champ.
    function norm(key, v) {
        var f = field(key);
        if (!f || f.max === f.min || v === undefined)
            return -1;
        return (Number(v) - f.min) / (f.max - f.min);
    }
    readonly property var shown: controls.dragging ? controls.preview : value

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
        hasGraph: page.indicator === "stereo"
        graphFirst: false
        StageControls {
            dspLibrary: page.dspLibrary
            id: controls
            objectName: "stage-controls"
            Layout.fillWidth: true
            client: page.client
            hideState: true
            filter: body.filterText
            dspTarget: page.dspTarget
            stage: page.stage
            value: page.value
            descriptors: page.descriptors
            context: page.context
            docs: page.docs
        }
        graph: Rectangle {
            anchors.fill: parent
            visible: page.indicator === "stereo"
            color: Theme.bgSurface; radius: Theme.radiusCard; border.color: Theme.borderStrong

            StereoPosition {
                id: stereo
                objectName: "indicator-stereo"
                visible: page.indicator === "stereo"
                anchors.fill: parent
                anchors.margins: 16
                position: Math.max(0, page.norm("balance", page.value.balance))
                previewPosition: controls.dragging ? page.norm("balance", controls.preview.balance) : -1
                spread: page.context.width >= 2 && page.shown.useSplay ? page.norm("spread", page.shown.spread) : -1
                spreadCenter: page.context.width >= 2 && page.shown.useSplay ? Math.max(0, page.norm("center", page.shown.center)) : 0.5
                level: page.shown.mute ? 0 : Math.max(0, page.norm("volume", page.shown.volume))
                active: !page.value.mute
            }

            Text {
                objectName: "stereo-mode-label"
                visible: stereo.visible && page.context.width >= 2
                anchors.left: stereo.left
                anchors.right: stereo.right
                anchors.bottom: stereo.bottom
                text: page.value.useSplay ? qsTr("Spatialisation Splay") : qsTr("Sommation stéréo")
                color: Theme.textPrimary
                font.pixelSize: Theme.fontNormal
            }
        }
    }
}
