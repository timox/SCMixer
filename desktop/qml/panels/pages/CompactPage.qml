import QtQuick
import QtQuick.Layouts
import "../../controls"
import "../../graphs"
import SCMixer.Theme
import "../../controls/Contract.js" as Contract

// Étage sans courbe de fréquence : réglages à gauche, indicateur graphique à droite.
// indicator "none" : réglages seuls (les vumètres sont dans la gouttière de l'espace de travail) ;
// "stereo" : position stéréo (balance, écartement en mode Splay, niveau) ;
// "pitch" : position sur la plage de transposition, rapport de hauteur, mélange direct / décalé.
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

    implicitHeight: compactLayout.implicitHeight

    GridLayout {
        id: compactLayout
        anchors.fill: parent
        columns: width >= stereo.implicitWidth + Theme.cellWidthDense + columnSpacing ? 2 : 1
        columnSpacing: 12
        StageControls {
            dspLibrary: page.dspLibrary
            id: controls
            objectName: "stage-controls"
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignTop
            client: page.client
            title: page.descriptors.label || ""
            dspTarget: page.dspTarget
            stage: page.stage
            value: page.value
            descriptors: page.descriptors
            context: page.context
            docs: page.docs
        }
        Rectangle {
            visible: page.indicator !== "none"
            Layout.fillWidth: compactLayout.columns === 1
            Layout.minimumWidth: 0
            Layout.preferredWidth: Math.min(page.width, 420)
            Layout.preferredHeight: 200
            Layout.alignment: Qt.AlignTop
            color: Theme.panel; radius: Theme.radiusXl; border.color: Theme.line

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

            Column {
                objectName: "indicator-pitch"
                visible: page.indicator === "pitch"
                anchors.fill: parent
                anchors.margins: 16
                spacing: 10
                Text {
                    text: "Rapport de hauteur ×" + Math.pow(2, Number(page.shown.semitones) / 12).toFixed(3)
                    color: Theme.text
                    font.pixelSize: Theme.fontTitle
                }
                Item {
                    width: parent.width
                    height: 28
                    Rectangle { y: 10; width: parent.width; height: 8; radius: Theme.radiusSm; color: Theme.meterBg }
                    Rectangle { x: parent.width / 2 - 1; width: 2; height: parent.height; color: Theme.line }
                    Rectangle {
                        x: Math.max(0, page.norm("semitones", page.shown.semitones)) * parent.width - 4
                        width: 8; height: parent.height; radius: Theme.radiusXs
                        color: controls.dragging ? Theme.preview : Theme.accent
                    }
                }
                Text { text: "Mélange : direct ← → transposé"; color: Theme.dim; font.pixelSize: Theme.fontSmall }
                Rectangle {
                    width: parent.width
                    height: 10
                    radius: Theme.radiusSm
                    color: Theme.meterBg
                    Rectangle {
                        width: parent.width * Math.max(0, page.norm("blend", page.shown.blend))
                        height: parent.height; radius: Theme.radiusSm
                        color: Theme.bandMid
                    }
                }
            }
        }
    }
}
