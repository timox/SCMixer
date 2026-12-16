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
    readonly property var pairs: parse(text)
    readonly property string hint: pairs
        ? qsTr("Source (1 à %1) vers destination (1 à %2). Exemple : 1:1.").arg(sourceWidth).arg(targetWidth)
        : qsTr("Indiquez les paires sans doublon, par exemple 1:1. Source de 1 à %1, destination de 1 à %2.").arg(sourceWidth).arg(targetWidth)
    font.family: Theme.fontMono
    font.pixelSize: Theme.fontMonoNormal
    placeholderText: qsTr("Exemple stéréo : 1:1, 2:2")
    Accessible.name: qsTr("Canaux de la source vers la destination")
    Accessible.description: hint
}
