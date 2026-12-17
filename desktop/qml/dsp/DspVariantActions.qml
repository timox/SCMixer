import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import SCMixer.Theme
import "../controls"

ColumnLayout {
    id: list
    required property var editor
    spacing: Theme.graphControlGap

    ActionButton {
        visible: editor.variants.length === 0 && editor.idle
        text: qsTr("Recharger les variantes")
        onClicked: editor.resource.refresh()
    }
    Repeater {
        id: picker
        objectName: "dsp-variant-picker"
        model: editor.variants
        delegate: Button {
            id: row
            required property var modelData
            readonly property string detail: modelData.native ? qsTr("Traitement d’origine · protégé")
                : editor.appliedVariant?.id === modelData.id ? qsTr("Appliquée à %1").arg(editor.targetLabel)
                : editor.target ? qsTr("Non appliquée à %1").arg(editor.targetLabel) : qsTr("Variante personnelle")
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            implicitWidth: 0
            padding: Theme.graphSectionGap
            checked: editor.selectedId === modelData.id
            enabled: !editor.resource?.pending
            Accessible.name: modelData.name
            Accessible.description: detail
            onClicked: editor.select(modelData.id)
            background: Rectangle {
                radius: Theme.radiusControl
                color: row.checked ? Theme.selectionZone3 : Theme.bgPanel
                border.color: row.visualFocus || row.checked ? Theme.accent : Theme.borderStrong
            }
            contentItem: RowLayout {
                spacing: Theme.graphControlGap
                Label {
                    text: row.modelData.native ? "🔒" : "⧉"
                    color: Theme.accent
                    Accessible.ignored: true
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 0
                    Label {
                        Layout.fillWidth: true
                        text: row.modelData.name
                        textFormat: Text.PlainText
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                        color: Theme.textPrimary
                    }
                    Label {
                        Layout.fillWidth: true
                        text: row.detail
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        font.pixelSize: Theme.fontCaption
                        color: Theme.textSecondary
                    }
                }
            }
        }
    }
    ActionButton {
        objectName: "dsp-variant-copy-native"
        Layout.fillWidth: true
        label: editor.editable ? qsTr("Nouvelle variante de celle-ci") : qsTr("Créer une variante pour modifier")
        enabled: editor.idle && !!editor.selected
        onClicked: editor.resource.duplicate(editor.selectedId)
    }
    ActionButton {
        id: fromTarget
        objectName: "dsp-variant-copy-current"
        Layout.fillWidth: true
        implicitWidth: 0
        visible: editor.editable && !editor.effect
        label: editor.target ? qsTr("Nouvelle variante depuis %1").arg(editor.targetLabel)
                             : qsTr("Nouvelle variante depuis la cible")
        clip: true
        contentItem: Label {
            text: fromTarget.text
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            color: Theme.textPrimary
            font.pixelSize: Theme.fontSmall
        }
        Accessible.description: editor.targetLabel
        enabled: editor.idle && !!editor.target
        onClicked: editor.resource.copyCurrent(editor.target)
    }
}
