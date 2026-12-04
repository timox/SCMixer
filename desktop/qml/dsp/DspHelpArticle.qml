import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import SCMixer.Theme
import "../controls"
import "DspSheetModel.js" as SheetModel

ScrollView {
    id: article
    objectName: "schelp-article"
    required property var sheet
    required property string className
    property var resource: null
    readonly property var document: resource?.document || ({})
    contentWidth: availableWidth
    clip: true
    Component.onCompleted: {
        resource = sheet.dspLibrary.help(className, article)
        resource?.refresh()
    }
    component Paragraph: Text {
        Layout.fillWidth: true
        visible: text.length > 0
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        color: Theme.text
    }
    ColumnLayout {
        width: article.availableWidth
        spacing: Theme.graphSectionGap
        Paragraph {
            text: article.resource?.loading ? qsTr("Chargement de %1…").arg(article.className)
                  : article.resource?.error || ""
            color: article.resource?.error ? Theme.stateDangerText : Theme.textSecondary
        }
        ActionButton {
            visible: !!article.resource?.error
            label: qsTr("Réessayer")
            onClicked: article.resource.refresh()
        }
        RowLayout {
            Layout.fillWidth: true
            Paragraph {
                text: qsTr("Aide locale SuperCollider · %1.schelp · en anglais").arg(article.className)
                color: Theme.textSecondary
            }
            ActionButton {
                label: qsTr("Ouvrir dans l’aide SC ↗")
                onClicked: Qt.openUrlExternally(article.sheet.dspLibrary.helpUrl(article.className))
            }
        }
        Paragraph { text: article.document.title || ""; font.pixelSize: Theme.fontPanelTitle; font.bold: true; color: Theme.textTitle }
        Paragraph { text: article.document.summary || "" }
        Paragraph { text: article.document.description || "" }
        Paragraph { text: (article.document.methods || []).join(" · "); font.family: Theme.fontMono; color: Theme.accent }
        Paragraph { text: article.document.arguments?.length ? qsTr("Arguments") : ""; font.bold: true }
        Repeater {
            model: article.document.arguments || []
            delegate: RowLayout {
                id: argument
                required property var modelData
                readonly property var labels: SheetModel.controlLabels(article.sheet.functions,
                    article.sheet.descriptors.fields || [], article.className, modelData.name)
                Layout.fillWidth: true
                spacing: Theme.graphSectionGap
                Paragraph {
                    Layout.fillWidth: false
                    Layout.preferredWidth: Theme.fontNormal * 6
                    Layout.alignment: Qt.AlignTop
                    text: argument.modelData.name
                    font.family: Theme.fontMono
                    font.weight: Font.DemiBold
                }
                Paragraph { text: argument.modelData.text || "" }
                Paragraph {
                    Layout.fillWidth: false
                    Layout.maximumWidth: article.availableWidth / 3
                    Layout.alignment: Qt.AlignTop
                    text: argument.labels.join(" · ")
                    color: Theme.accent
                }
            }
        }
        Repeater {
            model: article.document.warnings || []
            delegate: Rectangle {
                required property string modelData
                Layout.fillWidth: true
                implicitHeight: warning.implicitHeight + Theme.graphSectionGap * 2
                color: Theme.cautionBg
                radius: Theme.radiusMd
                Text {
                    id: warning
                    anchors.fill: parent
                    anchors.margins: Theme.graphSectionGap
                    wrapMode: Text.Wrap
                    textFormat: Text.PlainText
                    text: qsTr("Avertissement · %1").arg(parent.modelData)
                    color: Theme.warn
                }
            }
        }
        Paragraph { text: article.document.examples?.length ? qsTr("Exemples") : ""; font.bold: true }
        Repeater {
            model: article.document.examples || []
            delegate: CodeView {
                required property string modelData
                Layout.fillWidth: true
                code: modelData
            }
        }
    }
}
