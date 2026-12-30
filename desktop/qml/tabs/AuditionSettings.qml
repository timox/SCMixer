pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs as Dialogs
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"

Styled.Dialog {
    id: dialog
    required property var resource
    property var config: ({})
    property string failure: ""
    property var target
    objectName: "audition-settings-dialog"
    title: qsTr("Écoute VST3 · Outils locaux")
    parent: Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(780, (parent?.width ?? 800) - Theme.space6)
    height: Math.min(720, (parent?.height ?? 740) - Theme.space6)
    help: config.locked ? qsTr("Configuration imposée par SCMIXER_VST_AUDITION · %1").arg(config.path)
        : qsTr("Choisissez les outils de confiance à utiliser sur ce poste. Les chemins marqués « selon le circuit » ne sont requis que par certains traitements.")
    onAboutToShow: {
        failure = ""
        config = resource.auditionSettings()
    }
    function save(reset) {
        const edits = {}
        if (!reset) {
            for (let i = 0; i < fields.count; ++i) {
                const row = fields.itemAt(i)
                if (row.path !== row.modelData.detected)
                    edits[row.modelData.key] = row.path
            }
        }
        failure = resource.saveAuditionSettings(edits)
        if (!failure) {
            config = resource.auditionSettings()
            if (!config.error && !reset) close()
        }
    }
    Dialogs.FileDialog {
        id: file
        onAccepted: dialog.target.path = dialog.resource.auditionPath(selectedFile)
    }
    Dialogs.FolderDialog {
        id: folder
        onAccepted: dialog.target.path = dialog.resource.auditionPath(selectedFolder)
    }
    contentItem: ColumnLayout {
        spacing: Theme.space3
        Label {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            text: dialog.failure || dialog.config.error || qsTr("Chemins obligatoires renseignés")
            color: dialog.failure || dialog.config.error ? Theme.warn : Theme.accent
        }
        ScrollView {
            id: scroll
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: availableWidth
            clip: true
            ColumnLayout {
                width: scroll.availableWidth - Theme.space4
                spacing: Theme.space2
                Repeater {
                    id: fields
                    model: dialog.config.fields ?? []
                    delegate: RowLayout {
                        id: row
                        required property var modelData
                        property alias path: input.text
                        Layout.fillWidth: true
                        Label {
                            Layout.preferredWidth: Math.min(180, scroll.availableWidth * 0.32)
                            wrapMode: Text.Wrap
                            color: row.modelData.valid ? Theme.textPrimary : Theme.warn
                            text: row.modelData.label + (row.modelData.optional ? qsTr(" · selon le circuit") : "")
                        }
                        Styled.TextField {
                            id: input
                            objectName: "audition-tool-" + row.modelData.key
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            readOnly: !!dialog.config.locked
                            text: row.modelData.value
                            placeholderText: qsTr("Non détecté")
                            Accessible.name: row.modelData.label
                            selectByMouse: true
                        }
                        ActionButton {
                            visible: !dialog.config.locked
                            text: qsTr("Choisir…")
                            Accessible.name: qsTr("Choisir · %1").arg(row.modelData.label)
                            onClicked: {
                                dialog.target = row
                                if (row.modelData.folder) folder.open()
                                else file.open()
                            }
                        }
                    }
                }
            }
        }
    }
    footer: Styled.DialogButtonBox {
        visible: !dialog.config.locked && !!dialog.config.fields
        ActionButton {
            text: qsTr("Rétablir la détection")
            onClicked: dialog.save(true)
        }
        ActionButton {
            objectName: "save-audition-settings"
            text: qsTr("Enregistrer")
            variant: "primary"
            onClicked: dialog.save(false)
        }
    }
}
