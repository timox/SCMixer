pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs as Dialogs
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"

Rectangle {
    id: panel
    required property string modelId
    required property var resource
    property bool ready: true
    property var files: ["", ""]
    readonly property var state: resource?.audition ?? ({})
    readonly property bool busy: !!state.phase && state.phase !== "error"
    readonly property bool live: sourceMode.currentIndex > 0
    objectName: "vst-audition"
    color: Theme.bgSurface
    radius: Theme.radiusCard
    border.color: Theme.borderHairline
    implicitHeight: body.implicitHeight + 2 * Theme.space3
    property string settingsError: ""
    function checkSettings() {
        settingsError = resource?.auditionSettings ? resource.auditionSettings().error ?? "" : ""
    }
    function openSettings() { settings.open() }
    AuditionSettings { id: settings; resource: panel.resource }
    Connections {
        target: panel.resource ?? null
        ignoreUnknownSignals: true
        function onAuditionSettingsChanged() { panel.checkSettings() }
    }
    onResourceChanged: if (visible) checkSettings()
    function reset() {
        if (resource?.stopAudition) resource.stopAudition()
        files = ["", ""]
        sourceMode.currentIndex = 0
        key.checked = true
    }
    onVisibleChanged: {
        if (visible) checkSettings()
        else if (modelId) reset()
    }
    onModelIdChanged: if (body && sourceMode && key) reset()
    ColumnLayout {
        id: body
        anchors.fill: parent
        anchors.margins: Theme.space3
        spacing: Theme.space2
        RowLayout {
            Layout.fillWidth: true
            Label {
                text: qsTr("Écoute de test")
                font.weight: Font.DemiBold
                font.pixelSize: Theme.fontTitle
                color: Theme.textStrong
            }
            Label {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: panel.settingsError || qsTr("Sources temporaires · hors session et VST3")
                textFormat: Text.PlainText
                color: panel.settingsError ? Theme.warn : Theme.textSecondary
            }
            ActionButton {
                text: qsTr("Réglages…")
                enabled: !panel.busy
                onClicked: panel.openSettings()
            }
            ActionButton {
                objectName: "audition-play"
                variant: "primary"
                text: panel.busy ? qsTr("Arrêter") : panel.live ? qsTr("Écouter en direct") : qsTr("Lecture")
                enabled: panel.busy ? panel.state.phase !== "stopping" : !panel.settingsError && panel.ready && (panel.live || !!panel.files[0])
                onClicked: {
                    if (panel.busy) panel.resource.stopAudition()
                    else {
                        key.checked = true
                        panel.resource.startAudition(panel.modelId, panel.live ? "" : panel.files[0],
                            panel.files[1], sourceMode.currentIndex)
                    }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Label { text: qsTr("Source de test"); color: Theme.textSecondary; Layout.preferredWidth: 120 }
            Styled.ComboBox {
                id: sourceMode
                objectName: "audition-source"
                Layout.fillWidth: true
                enabled: !panel.busy
                Accessible.name: qsTr("Signal de l’hôte")
                model: [qsTr("Lecteur de fichier"), qsTr("Entrée audio par défaut · mono 1"),
                    qsTr("Entrée audio par défaut · stéréo 1–2")]
            }
            Styled.CheckBox {
                id: key
                visible: !!panel.files[1] && panel.state.phase === "playing"
                text: qsTr("Envoyer le sidechain")
                checked: true
                onToggled: panel.resource.connectAuditionKey(checked)
            }
        }
        Repeater {
            model: [qsTr("Entrée hôte"), qsTr("Sidechain")]
            delegate: RowLayout {
                id: row
                required property int index
                required property string modelData
                Layout.fillWidth: true
                visible: index === 1 || !panel.live
                enabled: !panel.busy
                Label {
                    text: row.modelData
                    color: row.index ? Theme.warn : Theme.accent
                    Layout.preferredWidth: 120
                }
                Label {
                    Layout.fillWidth: true
                    elide: Text.ElideLeft
                    textFormat: Text.PlainText
                    text: panel.files[row.index] || (row.index ? qsTr("Facultatif") : qsTr("Aucun fichier"))
                }
                ActionButton {
                    text: panel.files[row.index] ? qsTr("Changer…") : qsTr("Choisir un fichier…")
                    Accessible.name: row.modelData + " · " + text
                    onClicked: chooser.open()
                }
                ActionButton {
                    visible: !!panel.files[row.index]
                    text: qsTr("Retirer")
                    onClicked: panel.files = row.index ? [panel.files[0], ""] : ["", panel.files[1]]
                }
                Dialogs.FileDialog {
                    id: chooser
                    title: row.modelData
                    nameFilters: [qsTr("Fichiers audio (*.wav *.wave *.aif *.aiff *.flac)")]
                    onAccepted: {
                        const files = panel.files.slice()
                        files[row.index] = panel.resource.auditionPath(selectedFile)
                        panel.files = files
                    }
                }
            }
        }
        Label {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            elide: Text.ElideRight
            maximumLineCount: 2
            wrapMode: Text.Wrap
            color: panel.state.phase === "error" || panel.live ? Theme.warn : Theme.textSecondary
            text: panel.state.message || (panel.live ? qsTr("Micro connecté ? Utilisez un casque pour éviter le larsen.")
                : qsTr("Lecture simultanée en boucle · sortie stéréo par défaut"))
            ToolTip.visible: hover.hovered && truncated
            ToolTip.text: text
            HoverHandler { id: hover }
        }
    }
}
