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
    property string htmlArticle: ""
    property bool requestedHtml: false
    function checkAlternative() {
        if (!resource?.error || requestedHtml || !sheet.dspLibrary?.readHelp) return
        requestedHtml = true
        sheet.dspLibrary.readHelp(className, article, (ok, body) => {
            if (ok && /^\s*<(?:!doctype\s+html|html)\b/i.test(body)) htmlArticle = body
        })
    }
    Connections {
        target: article.resource?.changed ? article.resource : null
        function onChanged() { article.checkAlternative() }
    }
    readonly property var document: resource?.document || ({})
    contentWidth: availableWidth
    clip: true
    Component.onCompleted: {
        resource = sheet.dspLibrary.help(className, article)
        resource?.refresh()
        checkAlternative()
    }
    component Paragraph: Text {
        Layout.fillWidth: true
        visible: text.length > 0
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        color: Theme.textPrimary
    }
    ColumnLayout {
        width: article.availableWidth
        spacing: Theme.graphSectionGap
        Paragraph {
            text: article.htmlArticle ? "" : article.resource?.loading ? qsTr("Chargement de %1…").arg(article.className)
                  : article.resource?.error || ""
            color: article.resource?.error ? Theme.stateDangerText : Theme.textSecondary
        }
        ActionButton {
            visible: !!article.resource?.error && !article.htmlArticle
            label: qsTr("Réessayer")
            onClicked: { article.requestedHtml = false; article.resource.refresh() }
        }
        TextEdit {
            Layout.fillWidth: true
            visible: article.htmlArticle.length > 0
            readOnly: true
            selectByMouse: true
            textFormat: TextEdit.RichText
            wrapMode: TextEdit.Wrap
            text: article.htmlArticle
            font.pixelSize: Theme.fontNormal
            color: Theme.textPrimary
        }
        GridLayout {
            Layout.fillWidth: true
            columns: width < Theme.cellWidth * 3 ? 1 : 2
            columnSpacing: Theme.graphSectionGap
            Paragraph {
                Layout.fillWidth: false
                text: article.document.title || ""
                font.pixelSize: Theme.fontPanelTitle
                font.weight: Font.DemiBold
                color: Theme.textStrong
            }
            Paragraph { text: article.document.summary || ""; color: Theme.textSecondary }
        }
        Paragraph { text: article.document.description || "" }
        Pane {
            visible: !!(article.document.arguments?.length || article.document.methods?.length)
            Layout.fillWidth: true
            padding: Theme.graphSectionGap
            background: Rectangle { radius: Theme.radiusControl; color: Theme.bgSurface; border.color: Theme.borderStrong }
            contentItem: ColumnLayout {
                spacing: Theme.graphSectionGap
                Paragraph {
                    text: [(article.document.methods || []).map(method => article.className + "." + method).join(", "),
                           article.document.arguments?.length ? qsTr("Arguments") : ""].filter(Boolean).join(" · ")
                    font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal
                    font.weight: Font.Medium
                    color: Theme.textSecondary
                }
                Repeater {
                    model: article.document.arguments || []
                    delegate: ColumnLayout {
                        id: argument
                        required property var modelData
                        readonly property var labels: SheetModel.controlLabels(article.sheet.functions,
                            article.sheet.descriptors.fields || [], article.className, modelData.name)
                        readonly property bool signalInput: article.sheet.functions.some(group =>
                            group.name.startsWith(article.className + ".") && group.parameters.some(
                                param => param.name === modelData.name && param.access === "signal"))
                        Layout.fillWidth: true
                        Rectangle { Layout.fillWidth: true; implicitHeight: Theme.radiusHair; color: Theme.borderStrong }
                        GridLayout {
                            id: argumentLayout
                            Layout.fillWidth: true
                            columns: article.availableWidth < Theme.cellWidth * 5 ? 1 : 3
                            columnSpacing: Theme.graphSectionGap
                            rowSpacing: Theme.graphControlGap
                            Paragraph {
                                Layout.fillWidth: argumentLayout.columns === 1
                                Layout.preferredWidth: argumentLayout.columns === 1 ? implicitWidth : article.availableWidth / 5
                                Layout.alignment: Qt.AlignTop
                                text: argument.modelData.name
                                font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal
                                font.weight: Font.Medium
                            }
                            Paragraph { Layout.minimumWidth: 0; text: argument.modelData.text || "" }
                            Paragraph {
                                Layout.fillWidth: argumentLayout.columns === 1
                                Layout.preferredWidth: argumentLayout.columns === 1 ? implicitWidth : article.availableWidth / 4
                                Layout.alignment: Qt.AlignTop
                                text: argument.labels.length ? "→ " + argument.labels.join(" · ")
                                      : argument.signalInput ? qsTr("Signal du graphe") : ""
                                color: argument.labels.length ? Theme.accent : Theme.textSecondary
                            }
                        }
                    }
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
                radius: Theme.radiusControl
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
        Repeater {
            model: article.document.examples || []
            delegate: Pane {
                id: example
                required property int index
                required property string modelData
                Layout.fillWidth: true
                padding: Theme.graphSectionGap
                background: Rectangle { radius: Theme.radiusControl; color: Theme.bgSurface; border.color: Theme.borderStrong }
                contentItem: CodeView {
                    heading: article.document.examples.length > 1 ? qsTr("Exemple %1").arg(example.index + 1) : qsTr("Exemple")
                    code: example.modelData
                }
            }
        }
    }
}
