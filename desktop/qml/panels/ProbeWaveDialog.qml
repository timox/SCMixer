pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Dialogs as Dialogs
import SCMixer.Style as Styled
import SCMixer.Theme

ProbeAnalysisDialog {
    id: panel
    title: qsTr("Analyser un WAV")
    help: qsTr("Une seconde de WAV PCM 16/24 ou flottant 32. Laissez les fréquences vides pour la musique. Test sinusoïdal stable en Hz entiers pour THD, deux sons pour les produits d’intermodulation.")
    chooseText: qsTr("WAV A…")
    filter: qsTr("Audio (*.wav *.WAV)")
    ready: offset.acceptableInput && channel.acceptableInput && Number(channel.text)>0
        && (!tone.text || Number(tone.text)>0) && (!other.text || !tone.text || Number(other.text)>0)
    onAnalyze: journal.analyzeWave({a: path,channel:Number(channel.text),ms:Number(offset.text),first:Number(tone.text),second:tone.text ? Number(other.text) : 0})
    component Field: Styled.TextField {
        Layout.fillWidth: true
        validator: RegularExpressionValidator { regularExpression: /[0-9]{1,9}/ }
        Accessible.name: placeholderText
    }
    fields: ColumnLayout {
        width: parent ? parent.width : 0
        RowLayout {
            Label { text: qsTr("Canal"); color: Theme.textPrimary }
            Field { id: channel; text: "1"; placeholderText: qsTr("Canal") }
            Label { text: qsTr("Début (ms)"); color: Theme.textPrimary }
            Field { id: offset; text: "0"; placeholderText: qsTr("Début (ms)") }
        }
        RowLayout {
            Field { id: tone; placeholderText: qsTr("Test · Hz (facultatif)") }
            Field { id: other; placeholderText: qsTr("Second son · Hz"); enabled: !!tone.text }
        }
    }
}
