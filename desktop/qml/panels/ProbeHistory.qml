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
    title: qsTr("Analyser les mesures")
    help: qsTr("Temps de réception depuis le début de la prise, en secondes. Bornes vides pour tout lire. La fin est exclue. Les maxima sont datés en millisecondes depuis le départ.")
    Dialogs.FileDialog {
        id: file
        title: qsTr("Ouvrir un journal de mesures")
        nameFilters: [qsTr("Mesures SCMixer (*.jsonl)")]
        onAccepted: panel.path = selectedFile
    }
    property url path
    property bool requested: false
    onClosed: requested = false
    contentItem: ColumnLayout {
        Styled.Button {
            enabled: !panel.journal?.busy
            text: qsTr("Choisir un journal…")
            onClicked: file.open()
        }
        Label {
            Layout.fillWidth: true
            elide: Text.ElideMiddle
            textFormat: Text.PlainText
            color: Theme.textPrimary
            text: panel.path.toString()
        }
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
            Styled.Button {
                text: panel.journal?.busy ? qsTr("Analyse…") : qsTr("Analyser")
                enabled: !!panel.journal && !panel.journal.busy && panel.path.toString().length > 0
                    && (!begin.text || begin.acceptableInput) && (!end.text || end.acceptableInput)
                onClicked: { panel.requested = true; panel.journal.analyze(panel.path,Number(begin.text.replace(",",".")),end.text ? Number(end.text.replace(",",".")) : -1) }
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
