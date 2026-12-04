import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import SCMixer.Theme
import "../controls"
ScrollView {
    id: codeArea
    required property var sheet
    clip: true
    contentWidth: availableWidth
    ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
    ColumnLayout {
        width: codeArea.availableWidth
        spacing: 8
        Text {
            Layout.fillWidth: true
            visible: !!codeArea.sheet.appliedVariant
            text: codeArea.sheet.appliedVariant ? qsTr("Formule appliquée · %1").arg(codeArea.sheet.appliedVariant.name) : ""
            textFormat: Text.PlainText
            color: Theme.accent
            wrapMode: Text.Wrap
        }
        CodeView {
            Layout.fillWidth: true
            visible: !!codeArea.sheet.appliedVariant
            code: codeArea.sheet.appliedVariant?.formula || ""
        }
        Text {
            Layout.fillWidth: true
            visible: text !== ""
            text: codeArea.sheet.appliedVariant && codeArea.sheet.appliedVariant.note
                  ? qsTr("Note de la variante appliquée · %1").arg(codeArea.sheet.appliedVariant.note) : ""
            textFormat: Text.PlainText
            color: Theme.dim
            wrapMode: Text.Wrap
        }
        Text {
            Layout.fillWidth: true
            text: codeArea.sheet.appliedVariant ? qsTr("Code d’origine · %1").arg((codeArea.sheet.implementation || {}).source || "")
                                       : (codeArea.sheet.implementation || {}).source || ""
            color: Theme.accent
            font.family: Theme.fontMono
        }
        Text {
            Layout.fillWidth: true
            color: Theme.dim
            wrapMode: Text.Wrap
            text: (codeArea.sheet.implementation || {}).fixed || ""
            visible: text !== ""
        }
        CodeView {
            objectName: "dsp-source-code"
            Layout.fillWidth: true
            code: codeArea.sheet.implementation?.code || ""
        }
    }
}
