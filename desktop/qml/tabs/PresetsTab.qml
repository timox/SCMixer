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
    property var circuitSession: null
    property string circuitId: ""
    property string circuitName: ""
    signal circuitRequested(string id, string target, string name)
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

        ColumnLayout {
            visible: !!tab.circuitId
            Layout.fillWidth: true
            Label {
                Layout.fillWidth: true
                text: qsTr("Session · %1").arg(tab.circuitName)
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: Theme.textStrong
            }
            Flow {
                Layout.fillWidth: true
                spacing: Theme.space2
                ActionButton {
                    objectName: "save-current-circuit"
                    variant: "primary"
                    text: qsTr("Enregistrer la session")
                    enabled: !!tab.circuitSession && !tab.circuitSession.busy
                    onClicked: tab.circuitSession.decide("save")
                }
                ActionButton {
                    objectName: "session-studio"
                    text: qsTr("Studio graphique…")
                    enabled: !!tab.circuitSession?.savedId && !tab.circuitSession.dirty && !tab.circuitSession.busy
                        && (tab.resource?.list || []).some(row => row.id === tab.circuitSession.savedId)
                    onClicked: tab.resource.preparePortable(tab.circuitSession.savedId)
                }
                ActionButton {
                    text: qsTr("Revenir à la carte")
                    onClicked: tab.circuitRequested(tab.circuitId, "", tab.circuitName)
                }
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: tab.circuitSession?.error ? Theme.warn : Theme.textSecondary
                text: tab.circuitSession?.status ?? ""
            }
        }
        RowLayout {
            visible: !tab.circuitId
            Layout.fillWidth: true
            Label { text: qsTr("Nom"); color: Theme.textSecondary }
            Styled.TextField {
                id: nameField
                objectName: "field-preset-name"
                Layout.fillWidth: true
                maximumLength: 60
                placeholderText: qsTr("Nom de la session ou du modèle")
            }
        }
        Flow {
            visible: !tab.circuitId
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
            visible: !tab.circuitId
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: qsTr("Enregistrer comme modèle conserve les sorties physiques Master et Cue et les sondes de la carte, sans historique. Appliquer remplace la session.")
            color: Theme.textSecondary
            font.pixelSize: Theme.fontSmall
        }
        Label {
            visible: !tab.circuitId
            text: qsTr("Créer un point de départ DJ")
            color: Theme.textPrimary
            font.weight: Font.DemiBold
        }
        RowLayout {
            visible: !tab.circuitId
            Layout.fillWidth: true
            Styled.ComboBox {
                id: mixer
                objectName: "mixer-source"
                Layout.fillWidth: true
                Accessible.name: qsTr("Entrées du mixeur DJ")
                model: [qsTr("Mix · 4 platines sur 1–8")].concat(tab.mixers.map(s => s.name + " · " + s.pairs))
                readonly property var source: tab.mixers[currentIndex-1]
            }
            ActionButton {
                objectName: "create-mix"
                enabled: mixer.currentIndex >= 0
                text: mixer.source ? qsTr("Séparer en %1 tranches DJ").arg(mixer.source.count) : qsTr("Créer le modèle de départ Mix")
                onClicked: {
                    const name = nameField.text.trim()
                    if (mixer.source)
                        tab.resource.saveMixer(name || qsTr("DJ · %1 tranches · %2").arg(mixer.source.count).arg(mixer.source.name).slice(0,60), mixer.source.id)
                    else
                        tab.resource.saveModel(name || qsTr("Mix · 4 platines"), true)
                }
            }
        }
        Label {
            visible: !tab.circuitId
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            color: Theme.textSecondary
            font.pixelSize: Theme.fontSmall
            text: (mixer.source ? qsTr("Le modèle de départ remplace %1 et ses traitements par des tranches DJ neutres (%2). Les autres sources restent dans la copie. ").arg(mixer.source.name).arg(mixer.source.pairs) : qsTr("Modèle de départ avec quatre platines neutres sur les entrées 1–8. "))
                + qsTr("Gain et fader à 0 dB, EQ neutre, VCF contourné, Cue coupé. Pour conserver vos réglages et traitements, utilisez « Enregistrer comme modèle ».")
        }
        Label {
            objectName: "model-notice"
            visible: !tab.circuitId && !!text
            text: tab.resource?.modelNotice ?? ""
            textFormat: Text.PlainText
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            readonly property string details: tab.resource?.modelNoticeDetails ?? ""
            color: details ? Theme.warn : Theme.textPrimary
            HoverHandler { id: modelNoticeHover }
            Styled.ToolTip.visible: modelNoticeHover.hovered && !!details
            Styled.ToolTip.text: details
        }
        RowLayout {
            visible: !tab.circuitId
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
                text: (tab.buildInfo.phase === "error" ? qsTr("Maquette Mixer indisponible · %1") : qsTr("Maquette Mixer · %1"))
                      .arg(tab.buildInfo.name ?? "") + "\n" + (tab.buildInfo.message ?? "")
                color: tab.buildInfo.phase === "error" ? Theme.warn : Theme.textPrimary
            }
            Flow {
                Layout.fillWidth: true
                spacing: 6
                ActionButton {
                    text: qsTr("Fermer")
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
            visible: !tab.circuitId
            model: tab.circuitId ? [] : tab.resource?.list || []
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
                    Text { text: modelData.deliveryTarget === "vst3" ? qsTr("VST3 · %1").arg(modelData.name) : modelData.withOutputs ? qsTr("Standalone · %1").arg(modelData.name) : modelData.name; color: Theme.textPrimary; font.pixelSize: Theme.fontNormal; Layout.fillWidth: true; elide: Text.ElideRight }
                    Text { text: modelData.id + " · " + new Date(modelData.createdAt).toLocaleString(Qt.locale(), Locale.ShortFormat); color: Theme.textSecondary; font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal }
                    ActionButton {
                        objectName: "edit-circuit"
                        visible: !!modelData.circuit
                        text: qsTr("Ouvrir le circuit…")
                        onClicked: tab.circuitRequested(modelData.id, modelData.deliveryTarget, modelData.name)
                    }
                    ActionButton {
                        objectName: "optimize-model"
                        visible: !!modelData.withOutputs || modelData.deliveryTarget === "vst3"
                        text: qsTr("Studio graphique…")
                        Accessible.description: qsTr("Ouvrir la maquette de la cible du modèle")
                        onClicked: tab.resource.preparePortable(modelData.id)
                    }
                    ConfirmButton {
                        objectName: "apply"
                        visible: !tab.circuitId && !modelData.circuit && !modelData.effectsOnly && modelData.deliveryTarget !== "vst3"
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
