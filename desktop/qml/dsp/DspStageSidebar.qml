import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import SCMixer.Theme
import "../controls"
import "DspSheetModel.js" as SheetModel

Pane {
    id: sidebar
    required property var sheet
    property bool sharedRegion: false
    signal showCode()
    signal createVariant()
    readonly property var excerpt: SheetModel.sourceExcerpt(sheet.implementation)
    padding: Theme.graphFramePadding
    background: Rectangle { color: Theme.bgRaised; border.color: Theme.borderStrong; radius: Theme.radiusControl }
    contentItem: ColumnLayout {
        spacing: Theme.graphSectionGap
        RowLayout {
            Layout.fillWidth: true
            Label { Layout.fillWidth: true; text: qsTr("Code de l’étage"); font.weight: Font.DemiBold; color: Theme.textStrong }
            ActionButton {
                objectName: "dictionary-open-code"
                label: qsTr("Voir la SynthDef")
                enabled: !!sidebar.excerpt.code
                onClicked: sidebar.showCode()
            }
        }
        ScrollView {
            id: codeScroll
            Layout.fillWidth: true
            Layout.fillHeight: !!sidebar.excerpt.code
            Layout.preferredHeight: sidebar.excerpt.code ? Theme.sidePanelWidth : emptyCode.implicitHeight + topPadding + bottomPadding
            contentWidth: availableWidth
            clip: true
            padding: Theme.graphSectionGap
            background: Rectangle { color: Theme.bgPanel; radius: Theme.radiusSmall }
            ColumnLayout {
                width: codeScroll.availableWidth
                CodeView {
                    id: codeView
                    objectName: "dictionary-context-code"
                    visible: !!code
                    Layout.fillWidth: true
                    code: sidebar.excerpt.code
                    firstLine: sidebar.excerpt.firstLine
                    highlight: sidebar.sharedRegion ? null : sidebar.excerpt.range
                }
                Label {
                    id: emptyCode
                    visible: !sidebar.excerpt.code
                    Layout.fillWidth: true
                    text: qsTr("Aucun extrait publié pour cet étage.")
                    color: Theme.textSecondary
                    wrapMode: Text.Wrap
                }
            }
        }
        Label {
            Layout.fillWidth: true
            visible: sidebar.sharedRegion
            text: qsTr("Cette région est commune à plusieurs étages. Le moteur ne publie pas de plage plus précise.")
            color: Theme.textSecondary
            wrapMode: Text.Wrap
        }
        ActionButton {
            visible: sidebar.sheet.hasVariants
            label: qsTr("Créer une variante…")
            objectName: "dictionary-create-variant"
            onClicked: sidebar.createVariant()
        }
        Label { text: qsTr("Notes"); font.weight: Font.DemiBold; color: Theme.textStrong }
        DspNotesTab {
            objectName: "dictionary-context-notes"
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredHeight: Theme.sidePanelWidth / 2
            sheet: sidebar.sheet
        }
    }
}
