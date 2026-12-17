import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../controls"
import SCMixer.Theme

Item {
    id: tab
    required property var resource
    signal renderRequested()
    property bool running: false
    property alias list: presetList
    property double pendingSave: 0

    onVisibleChanged: if (visible && resource) resource.refresh()
    Connections {
        target: tab.resource
        function onSaved(request, name) {
            if (request === tab.pendingSave && nameField.text === name)
                nameField.clear()
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 10
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            Label { text: "Nom du preset"; color: Theme.textSecondary }
            Styled.TextField { id: nameField; objectName: "field-preset-name"; Layout.preferredWidth: 320 }
            Toggle { objectName: "button-save"; label: qsTr("Sauvegarder la session"); onToggled: tab.pendingSave = tab.resource.save(nameField.text) }
            Item { Layout.fillWidth: true }
        }
        Text {
            text: "Un preset est un instantané complet : sources, réglages, Master et Cue. L'appliquer remplace toute la session."
            color: Theme.textSecondary
            font.pixelSize: Theme.fontSmall
        }
        RowLayout {
            Layout.fillWidth: true
            ActionButton {
                objectName: "session-render"
                text: qsTr("Rendu hors ligne…")
                enabled: tab.running
                onClicked: tab.renderRequested()
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: Theme.textSecondary
                text: tab.running && tab.enabled ? qsTr("Dans Couloirs, rendre une source fichier en WAV après le Master.")
                                                 : qsTr("Démarrez le moteur pour rendre une source fichier.")
            }
        }
        ErrorBanner { Layout.fillWidth: true; text: tab.resource?.error || ""; onDismissed: tab.resource.dismissError() }

        ListView {
            id: presetList
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 4
            model: tab.resource?.list || []
            delegate: Rectangle {
                required property var modelData
                objectName: "preset-" + modelData.id
                width: presetList.width
                height: 40
                radius: Theme.radiusControl
                color: Theme.bgSurface
                border.color: Theme.borderStrong
                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 8
                    Text { text: modelData.name; color: Theme.textPrimary; font.pixelSize: Theme.fontNormal; Layout.fillWidth: true; elide: Text.ElideRight }
                    Text { text: modelData.id + " · " + new Date(modelData.createdAt).toLocaleString(Qt.locale(), Locale.ShortFormat); color: Theme.textSecondary; font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal }
                    ConfirmButton {
                        objectName: "apply"
                        text: "Appliquer"
                        confirmText: "Confirmer : remplace toute la session"
                        onConfirmed: tab.resource.load(modelData.id)
                    }
                    ConfirmButton {
                        objectName: "delete"
                        text: "Supprimer"
                        confirmText: "Confirmer la suppression"
                        onConfirmed: tab.resource.remove(modelData.id)
                    }
                }
            }
        }
    }
}
