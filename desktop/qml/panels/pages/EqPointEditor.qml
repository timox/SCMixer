import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import "../../controls"
import SCMixer.Theme

// Réglages d'un point de l'égaliseur (une bande par point) : forme, puis les seuls réglages qui agissent
// sur cette forme (largeur ou Q, gain, pente), et le retrait du point. Partagé par le panneau sous la courbe
// et le menu contextuel d'un point. Les plages viennent des descripteurs du moteur.
StageControls {
    id: editor
    required property string band
    required property var eqPage
    property bool showName: true
    readonly property var steep: eqPage.field(band + "Steep")
    collapsible: true
    title: eqPage.bandName(band)
    keys: eqPage.pointKeys(band, showName)

    Styled.ComboBox {
        objectName: "eq-band-shape"
        Accessible.name: qsTr("Forme du point")
        textRole: "label"
        model: editor.eqPage.shapes
        currentIndex: editor.eqPage.shapeIndex(editor.band)
        onActivated: index => {
            const band = editor.band;
            currentIndex = Qt.binding(() => editor.eqPage.shapeIndex(editor.band));
            editor.eqPage.setShape(band, index);
        }
    }
    SegmentedControl {
        objectName: "eq-band-slope"
        visible: !!editor.steep && editor.eqPage.shapeOf(editor.band).slope === true
        accessibleName: editor.steep?.label || ""
        model: [qsTr("12 dB/oct"), qsTr("24 dB/oct")]
        segmentNames: ["eq-band-slope-12", "eq-band-slope-24"]
        currentIndex: editor.eqPage.value[editor.band + "Steep"] === true ? 1 : 0
        onActivated: index => editor.eqPage.dspTarget?.setFields(editor.eqPage.stage, { [editor.band + "Steep"]: index === 1 })
    }
    ActionButton {
        objectName: "eq-remove-band"
        label: qsTr("Retirer le point")
        onClicked: editor.eqPage.setBand(editor.band, false)
    }
}
