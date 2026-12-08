import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import SCMixer.Theme
import "../controls"

Rectangle {
    id: panel
    required property var original
    required property bool compact
    property bool expanded: false
    readonly property bool opened: !compact || expanded
    objectName: "dsp-variant-comparison"
    implicitHeight: content.implicitHeight + 2 * Theme.graphFramePadding
    color: Theme.bgSurface
    radius: Theme.radiusCard
    border.color: Theme.borderStrong
    ColumnLayout {
        id: content
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Theme.graphFramePadding
        spacing: Theme.graphSectionGap
        SectionButton {
            objectName: "dsp-variant-comparison-toggle"
            visible: panel.compact
            Layout.fillWidth: true
            title: qsTr("Comparer à l’origine")
            expanded: panel.expanded
            onClicked: panel.expanded = !panel.expanded
        }
        Label {
            visible: !panel.compact
            text: qsTr("Comparer à l’origine")
            color: Theme.textStrong
            font.weight: Font.DemiBold
        }
        Label {
            visible: panel.opened && !!panel.original
            Layout.fillWidth: true
            text: qsTr("%1 · lecture seule").arg(panel.original?.name || "")
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            color: Theme.textSecondary
        }
        CodeView {
            objectName: "dsp-variant-original-code"
            visible: panel.opened && !!panel.original
            Layout.fillWidth: true
            code: panel.original?.formula || ""
        }
        Label {
            visible: panel.opened
            Layout.fillWidth: true
            text: qsTr("Ce qu’il faut savoir")
            font.weight: Font.DemiBold
            color: Theme.textStrong
        }
        Repeater {
            model: [
                qsTr("Créer une variante conserve les traitements de chaque source."),
                qsTr("Appliquer installe la SynthDef sur la cible choisie et conserve un instantané dans la session."),
                qsTr("Après modification d’une variante, chaque cible conserve son instantané jusqu’à la prochaine application."),
                qsTr("Après suppression d’une variante, les presets et les cibles gardent leur copie.")
            ]
            Label {
                required property string modelData
                visible: panel.opened
                Layout.fillWidth: true
                text: modelData
                wrapMode: Text.Wrap
                color: Theme.textSecondary
                font.pixelSize: Theme.fontSmall
            }
        }
    }
}
