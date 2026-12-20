pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Dialogs as Dialogs
import SCMixer.Style as Styled
import SCMixer.Theme

Styled.Dialog {
    id: panel
    required property var journal
    parent: Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(640, parent.width - Theme.space6)
    height: Math.min(600, parent.height - Theme.space6)
    title: qsTr("Analyser un WAV")
    help: qsTr("Une seconde de WAV PCM 16/24 ou flottant 32. Laissez les fréquences vides pour la musique. Test sinusoïdal stable en Hz entiers pour THD, deux sons pour les produits d’intermodulation.")
    property bool requested: false
    Dialogs.FileDialog {
        id: file
        title: qsTr("Ouvrir un WAV")
        nameFilters: [qsTr("Audio (*.wav *.WAV)")]
        onAccepted: panel.path = selectedFile
    }
    property url path
    component Field: Styled.TextField {
        Layout.fillWidth: true
        validator: RegularExpressionValidator { regularExpression: /[0-9]{1,9}/ }
        Accessible.name: placeholderText
    }
    onClosed: requested = false
    contentItem: ColumnLayout {
        RowLayout {
            Styled.Button { text: qsTr("WAV A…"); onClicked: file.open() }
            Label {
                Layout.fillWidth: true
                elide: Text.ElideMiddle
                textFormat: Text.PlainText
                color: Theme.textPrimary
                text: panel.path.toString()
            }
        }
        RowLayout {
            Label { text: qsTr("Canal"); color: Theme.textPrimary }
            Field { id: channel; text: "1"; placeholderText: qsTr("Canal") }
            Label { text: qsTr("Début (ms)"); color: Theme.textPrimary }
            Field { id: offset; text: "0"; placeholderText: qsTr("Début (ms)") }
        }
        RowLayout {
            Field { id: tone; placeholderText: qsTr("Test · Hz (facultatif)") }
            Field { id: other; placeholderText: qsTr("Second son · Hz"); enabled: !!tone.text }
            Styled.Button {
                text: panel.journal?.busy ? qsTr("Analyse…") : qsTr("Analyser")
                enabled: !!panel.journal && !panel.journal.busy && panel.path.toString().length > 0
                    && offset.acceptableInput && channel.acceptableInput && Number(channel.text)>0
                    && (!tone.text || Number(tone.text)>0) && (!other.text || !tone.text || Number(other.text)>0)
                onClicked: {
                    panel.requested = true
                    panel.journal.analyzeWave({a: panel.path,channel:Number(channel.text),ms:Number(offset.text),first:Number(tone.text),second:tone.text ? Number(other.text) : 0})
                }
            }
        }
        ScrollView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            TextArea {
                text: panel.requested ? (panel.journal?.reportText ?? "") : ""
                color: Theme.textPrimary
                textFormat: TextEdit.PlainText
                readOnly: true
                selectByMouse: true
                wrapMode: Text.WrapAnywhere
                background: Rectangle { color: Theme.bgInset }
            }
        }
    }
}
