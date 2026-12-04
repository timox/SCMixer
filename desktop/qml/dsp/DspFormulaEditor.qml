import QtQuick
import QtQuick.Controls
import SCMixer.Theme

ScrollView {
    id: view
    property alias text: editor.text
    property alias readOnly: editor.readOnly
    readonly property alias length: editor.length
    clip: true
    TextArea {
        id: editor
        objectName: "dsp-variant-formula"
        textFormat: TextEdit.PlainText
        wrapMode: TextEdit.NoWrap
        font.family: Theme.fontMono
        font.pixelSize: Theme.fontSmall
        color: Theme.text
        Accessible.name: qsTr("Formule de la variante")
        leftPadding: numbers.implicitWidth + Theme.graphSectionGap * 2
        background: Rectangle { color: Theme.bg; radius: Theme.radiusMd; border.color: Theme.line }
        Text {
            id: numbers
            x: Theme.graphSectionGap
            y: editor.topPadding
            font: editor.font
            color: Theme.textSecondary
            horizontalAlignment: Text.AlignRight
            text: Array.from({length: editor.lineCount}, (_, index) => String(index + 1)).join("\n")
        }
    }
}
