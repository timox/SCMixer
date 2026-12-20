pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Dialogs as Dialogs
import SCMixer.Style as Styled
import SCMixer.Theme

ProbeAnalysisDialog {
    id: panel
    title: qsTr("Analyser les mesures")
    help: qsTr("Temps de réception depuis le début de la prise, en secondes. Bornes vides pour tout lire. La fin est exclue. Les maxima sont datés en millisecondes depuis le départ.")
    chooseText: qsTr("Choisir un journal…")
    filter: qsTr("Mesures SCMixer (*.jsonl)")
    ready: (!begin.text || begin.acceptableInput) && (!end.text || end.acceptableInput)
    onAnalyze: journal.analyze(path,Number(begin.text.replace(",",".")),end.text ? Number(end.text.replace(",",".")) : -1)
    fields: ColumnLayout {
        width: parent ? parent.width : 0
        RowLayout {
            Styled.TextField {
                id: begin
                Layout.fillWidth: true
                placeholderText: qsTr("Début (s)")
                Accessible.name: placeholderText
                validator: RegularExpressionValidator {regularExpression: /[0-9]+([.,][0-9]+)?/}
            }
            Styled.TextField {
                id: end
                Layout.fillWidth: true
                placeholderText: qsTr("Fin (s)")
                Accessible.name: placeholderText
                validator: RegularExpressionValidator {regularExpression: /[0-9]+([.,][0-9]+)?/}
            }
        }
    }
}
