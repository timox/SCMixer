pragma ComponentBehavior: Bound
import QtQuick
import SCMixer.Style as Styled
import SCMixer.Theme
import "LanePresentation.js" as Presentation

Styled.TextField {
    required property int sourceWidth
    required property int targetWidth
    readonly property string suggested: Presentation.formatPairs(Presentation.defaultPairs(sourceWidth, targetWidth))
    function parse(value) { return Presentation.parsePairs(value, sourceWidth, targetWidth); }
    property string targetName: qsTr("Destination")
    readonly property var check: Presentation.inspectPairs(text,sourceWidth,targetWidth,targetName)
    readonly property var pairs: check.pairs ?? null
    readonly property string hint: check.hint
    font.family: Theme.fontMono
    font.pixelSize: Theme.fontMonoNormal
    placeholderText: qsTr("Exemple stéréo : 1:1, 2:2")
    Accessible.name: qsTr("Canaux de la source vers la destination")
    Accessible.description: hint
}
