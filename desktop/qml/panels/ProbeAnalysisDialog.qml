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
    required property string chooseText
    required property string filter
    required property Item fields
    required property bool ready
    signal analyze()
    readonly property bool canAnalyze: !!journal && !journal.busy && path.toString().length > 0 && ready
    property url path
    property bool requested: false
    onClosed: requested = false
    Dialogs.FileDialog {
        id: file
        title: panel.chooseText
        nameFilters: [panel.filter]
        onAccepted: panel.path = selectedFile
    }
    contentItem: ColumnLayout {
        RowLayout {
            Styled.Button { text: panel.chooseText; enabled: !panel.journal?.busy; onClicked: file.open() }
            Label {
                Layout.fillWidth: true
                elide: Text.ElideMiddle
                textFormat: Text.PlainText
                color: Theme.textPrimary
                text: panel.path.toString()
            }
        }
        Item {
            id: host
            Layout.fillWidth: true
            implicitHeight: panel.fields.implicitHeight
            children: [panel.fields]
            enabled: !panel.journal?.busy
        }
        Styled.Button {
            text: panel.journal?.busy ? qsTr("Analyse…") : qsTr("Analyser")
            enabled: panel.canAnalyze
            onClicked: { panel.requested = true; panel.analyze() }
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
