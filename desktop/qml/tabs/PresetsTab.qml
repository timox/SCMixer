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
            Label { text: qsTr("Nom"); color: Theme.textSecondary }
            Styled.TextField {
                id: nameField
                objectName: "field-preset-name"
                Layout.fillWidth: true
                maximumLength: 60
                placeholderText: qsTr("Nom de la session")
            }
        }
        Flow {
            Layout.fillWidth: true
            spacing: 6
            Toggle {
                objectName: "button-save"
                label: qsTr("Sauvegarder la session")
                onToggled: tab.pendingSave = tab.resource.save(nameField.text)
            }
            ActionButton {
                objectName: "save-model"
                text: qsTr("Enregistrer comme modèle")
                onClicked: tab.pendingSave = tab.resource.saveModel(nameField.text, false)
            }
        }
        Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: qsTr("Les modèles mémorisent aussi les sorties physiques Master et Cue. Appliquer remplace la session.")
            color: Theme.textSecondary
            font.pixelSize: Theme.fontSmall
        }
        RowLayout {
            Layout.fillWidth: true
            ActionButton {
                objectName: "create-mixxx"
                text: qsTr("Créer le modèle Mixxx")
                onClicked: tab.resource.saveModel(qsTr("Mixxx · 4 platines"), true)
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: Theme.textSecondary
                text: qsTr("4 paires stéréo sur 1–8 · 0 dB · EQ neutres · VCF et Cue coupés · sans crossfader. Cliquez sur Appliquer pour charger.")
            }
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
                    Text { text: modelData.withOutputs ? qsTr("Modèle · %1").arg(modelData.name) : modelData.name; color: Theme.textPrimary; font.pixelSize: Theme.fontNormal; Layout.fillWidth: true; elide: Text.ElideRight }
                    Text { text: modelData.id + " · " + new Date(modelData.createdAt).toLocaleString(Qt.locale(), Locale.ShortFormat); color: Theme.textSecondary; font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal }
                    ConfirmButton {
                        objectName: "apply"
                        text: "Appliquer"
                        confirmText: modelData.withOutputs ? qsTr("Remplacer session et sorties") : qsTr("Remplacer la session")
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
