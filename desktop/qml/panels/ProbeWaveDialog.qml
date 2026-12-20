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
        && (!panel.hasB || (Number(channelB.text)>0 && limit.acceptableInput && Number(limit.text)<=500))
    onAnalyze: measure("")
    property url secondPath
    readonly property bool hasB: secondPath.toString().length > 0
    Dialogs.FileDialog {
        id: secondFile
        title: qsTr("Comparer au WAV B")
        nameFilters: [qsTr("Audio (*.wav *.WAV)")]
        onAccepted: panel.secondPath = selectedFile
    }
    Dialogs.FileDialog {
        id: destination
        title: qsTr("Créer un nouveau WAV B − A sans écraser de fichier")
        fileMode: Dialogs.FileDialog.SaveFile
        defaultSuffix: "wav"
        nameFilters: [qsTr("Audio (*.wav)")]
        onAccepted: panel.measure(selectedFile)
    }
    function measure(dest) {
        requested = true
        journal.analyzeWave({a: path, channel: Number(channel.text), ms: Number(offset.text),
            first: Number(tone.text), second: tone.text ? Number(other.text) : 0,
            b: secondPath, channelB: Number(channelB.text), limit: Number(limit.text), match: match.checked, dest: dest})
    }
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
            Styled.Button { text: qsTr("WAV B…"); onClicked: secondFile.open() }
            Label {
                Layout.fillWidth: true
                elide: Text.ElideMiddle
                textFormat: Text.PlainText
                color: Theme.textPrimary
                text: panel.hasB ? panel.secondPath.toString() : qsTr("Facultatif · comparer au même instant")
            }
            Styled.Button { visible: panel.hasB; text: qsTr("Retirer B"); onClicked: panel.secondPath = "" }
        }
        RowLayout {
            visible: panel.hasB
            Label { text: qsTr("Canal B"); color: Theme.textPrimary }
            Field { id: channelB; text: "1"; placeholderText: qsTr("Canal B") }
            Label { text: qsTr("Retard ± ms (0 à 500)"); color: Theme.textPrimary }
            Field { id: limit; text: "0"; placeholderText: qsTr("Retard maximal") }
        }
        RowLayout {
            visible: panel.hasB
            Styled.CheckBox { id: match; text: qsTr("Ajuster A au RMS de B") }
            Styled.Button {
                text: qsTr("Exporter la différence…")
                enabled: panel.canAnalyze
                onClicked: destination.open()
            }
        }
        RowLayout {
            Field { id: tone; placeholderText: qsTr("Test · Hz (facultatif)") }
            Field { id: other; placeholderText: qsTr("Second son · Hz"); enabled: !!tone.text }
        }
    }
}
