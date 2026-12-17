import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import SCMixer.Theme
import "../controls"
import "DspSheetModel.js" as SheetModel
ScrollView {
    id: codeArea
    required property var sheet
    signal createVariant()
    property var selectedRange: null
    function showRange(range) {
        selectedRange = range
        Qt.callLater(() => {
            const row = sourceCode.sourceNumbers.indexOf(range.from)
            if (row < 0) return
            const listing = sourceCode.mapToItem(codeArea.contentItem.contentItem, 0, 0).y
            codeArea.contentItem.contentY = Math.max(0, Math.min(codeArea.contentItem.contentHeight - codeArea.availableHeight,
                listing + sourceCode.lineOffset(row)))
        })
    }
    clip: true
    contentWidth: availableWidth
    ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
    ColumnLayout {
        width: codeArea.availableWidth
        spacing: 8
        ActionButton {
            objectName: "dsp-code-create-variant"
            visible: codeArea.sheet.hasVariants
            label: qsTr("Créer une variante…")
            onClicked: codeArea.createVariant()
        }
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
            color: Theme.textSecondary
            wrapMode: Text.Wrap
        }
        Text {
            Layout.fillWidth: true
            text: codeArea.sheet.appliedVariant ? qsTr("Code d’origine · %1").arg((codeArea.sheet.implementation || {}).source || "")
                                       : (codeArea.sheet.implementation || {}).source || ""
            color: Theme.accent
            font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal
        }
        Text {
            Layout.fillWidth: true
            color: Theme.textSecondary
            wrapMode: Text.Wrap
            text: (codeArea.sheet.implementation || {}).fixed || ""
            visible: text !== ""
        }
        CodeView {
            objectName: "dsp-source-code"
            id: sourceCode
            Layout.fillWidth: true
            code: codeArea.sheet.implementation?.code || ""
            sourceNumbers: SheetModel.sourceNumbers(codeArea.sheet.implementation)
            highlight: codeArea.selectedRange
        }
    }
}
