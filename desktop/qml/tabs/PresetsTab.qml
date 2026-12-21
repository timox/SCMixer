import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../controls"
import SCMixer.Theme

Item {
    id: tab
    required property var resource
    readonly property var buildInfo: resource?.portable ?? ({})
    property string probeError: ""
    function saveCurrentModel() {
        probeError = ""
        try {
            pendingSave = resource.saveModel(nameField.text, false, readProbes())
        } catch (error) {
            probeError = qsTr("Impossible de sauvegarder les sondes · %1").arg(error.message)
        }
    }
    property var readProbes: () => []
    property var sources: null
    property var mixers: []
    function refreshMixers() {
        const choices = []
        for (let i=0; i<(sources?.count ?? 0); ++i) {
            const source = sources.get(i)
            const inputs = source.inputs || []
            if (inputs.length < 2 || !inputs.every(input => input.width === 2)) continue
            const pairs = inputs.map(input => input.first + "–" + (input.first + 1)).join(", ")
            choices.push({id:source.id, name:source.name || source.id, count:inputs.length, pairs})
        }
        mixers = choices
    }
    onSourcesChanged: refreshMixers()
    Connections {
        target: tab.sources
        function onConfigurationChanged() { tab.refreshMixers() }
    }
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
                onClicked: tab.saveCurrentModel()
            }
        }
        Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: qsTr("Enregistrer comme modèle conserve les sorties physiques Master et Cue et les sondes de la carte, sans historique. Appliquer remplace la session.")
            color: Theme.textSecondary
            font.pixelSize: Theme.fontSmall
        }
        RowLayout {
            Layout.fillWidth: true
            Styled.ComboBox {
                id: mixer
                objectName: "mixer-source"
                Layout.fillWidth: true
                Accessible.name: qsTr("Entrées du mixeur DJ")
                model: [qsTr("Mixxx · 4 platines sur 1–8")].concat(tab.mixers.map(s => s.name + " · " + s.pairs))
                readonly property var source: tab.mixers[currentIndex-1]
            }
            ActionButton {
                objectName: "create-mixxx"
                enabled: mixer.currentIndex >= 0
                text: mixer.source ? qsTr("Créer le modèle · %1 tranches").arg(mixer.source.count) : qsTr("Créer le modèle Mixxx")
                onClicked: {
                    if (mixer.source)
                        tab.resource.saveMixer(nameField.text.trim() || qsTr("DJ · %1 tranches · %2").arg(mixer.source.count).arg(mixer.source.name).slice(0,60),mixer.source.id)
                    else tab.resource.saveModel(qsTr("Mixxx · 4 platines"), true)
                }
            }
        }
        Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            color: Theme.textSecondary
            font.pixelSize: Theme.fontSmall
            text: (mixer.source ? qsTr("Dans la copie, %1 et sa chaîne sont remplacées par une tranche par paire (%2). Les autres sources restent en place. ").arg(mixer.source.name).arg(mixer.source.pairs) : qsTr("Nouvelle session à quatre platines. "))
                + qsTr("Gain et fader à 0 dB, EQ neutre, VCF contourné. Somme vers Master, Cue post-fader coupé. Vérifiez le niveau avant d’appliquer.")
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
        ErrorBanner { Layout.fillWidth: true; text: tab.probeError || tab.resource?.error || ""; onDismissed: { tab.probeError = ""; tab.resource.dismissError() } }

        ColumnLayout {
            visible: !!tab.buildInfo.phase
            Layout.fillWidth: true
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                textFormat: Text.PlainText
                text: qsTr("Windows · %1 · %2").arg(tab.buildInfo.name ?? "").arg(tab.buildInfo.message ?? "")
                color: tab.buildInfo.phase === "error" ? Theme.warn : Theme.textPrimary
            }
            Flow {
                Layout.fillWidth: true
                spacing: 6
                ActionButton {
                    objectName: "dispatch-model"
                    visible: tab.buildInfo.phase === "ready"
                    text: qsTr("Envoyer et compiler sur GitHub Actions")
                    onClicked: tab.resource.dispatchPortable()
                }
                ActionButton {
                    visible: !!tab.buildInfo.url
                    text: qsTr("Suivre sur GitHub")
                    onClicked: if (!Qt.openUrlExternally(tab.buildInfo.url)) tab.probeError = qsTr("Lien inaccessible · %1").arg(tab.buildInfo.url)
                }
                ActionButton {
                    visible: tab.buildInfo.phase !== "sending"
                    text: tab.buildInfo.phase === "ready" ? qsTr("Annuler") : qsTr("Fermer")
                    onClicked: tab.resource.dismissPortable()
                }
            }
        }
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
                    ActionButton {
                        objectName: "optimize-model"
                        visible: !!modelData.withOutputs
                        enabled: tab.buildInfo.phase !== "sending"
                        text: qsTr("Aperçu Mixer…")
                        onClicked: tab.resource.preparePortable(modelData.id)
                    }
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
