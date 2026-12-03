import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"

ColumnLayout {
    id: panel
    signal effectChosen(string path)
    required property var client
    required property var catalog
    readonly property var doc: catalog?.document || ({})
    readonly property bool connected: client?.connected === true
    readonly property bool editable: connected && !!doc.directories && !catalog?.loading && !doc.scanning
    property int section: 0
    readonly property var directories: doc.directories || []
    readonly property var excluded: doc.blacklist || []
    function refresh() {
        if (visible && connected && catalog && !catalog.loading) catalog.refresh()
    }
    onConnectedChanged: Qt.callLater(refresh)
    onVisibleChanged: Qt.callLater(refresh)
    Component.onCompleted: Qt.callLater(refresh)
    Timer {
        interval: 800
        repeat: true
        running: panel.visible && panel.connected && panel.doc.scanning === true
        onTriggered: panel.refresh()
    }
    function appendPath(path) {
        const value = path.trim()
        if (!value || !editable) return
        if (section === 1) catalog.save(directories.concat([value]), excluded)
        else catalog.save(directories, excluded.concat([value]))
    }
    function rows() {
        if (section === 0) {
            const query = filter.text.trim().toLocaleLowerCase()
            return (doc.effects || []).filter(effect => !query || (effect.name + " " + effect.path).toLocaleLowerCase().includes(query))
        }
        if (section === 1) return (doc.defaultDirectories || []).map(p => ({path:p, standard:true}))
                               .concat(directories.map(p => ({path:p})))
        if (section === 2) return excluded.map(p => ({path:p}))
        return doc.issues || []
    }
    RowLayout {
        Layout.fillWidth: true
        ActionButton {
            objectName: "vst-scan"
            label: qsTr("Analyser les dossiers")
            enabled: panel.editable
            onClicked: panel.catalog.scan()
        }
        Label {
            Layout.fillWidth: true
            color: Theme.dim
            wrapMode: Text.Wrap
            text: panel.doc.scanning ? qsTr("Analyse en cours…") : panel.doc.scannedAt
                ? qsTr("Dernière analyse le %1").arg(new Date(panel.doc.scannedAt).toLocaleString(Qt.locale(), Locale.ShortFormat))
                : qsTr("Aucune analyse terminée")
        }
    }
    Flow {
        Layout.fillWidth: true
        Layout.preferredHeight: childrenRect.height
        spacing: 4
        Repeater {
            model: [qsTr("Effets"), qsTr("Dossiers"), qsTr("Liste noire"), qsTr("Incidents")]
            delegate: ActionButton {
                required property int index
                required property string modelData
                objectName: "vst-section-" + index
                label: modelData
                checked: panel.section === index
                onClicked: { panel.section = index; entry.clear() }
            }
        }
    }
    Label {
        color: Theme.dim
        wrapMode: Text.Wrap
        Layout.fillWidth: true
        text: [qsTr("Effets VST3 disponibles pour les inserts de source."),
               qsTr("Dossiers standard et dossiers supplémentaires à analyser."),
               qsTr("Les modules exclus sont ignorés lors de l’analyse et de l’insertion."),
               qsTr("Modules que la dernière analyse n’a pas pu identifier.")][panel.section]
    }
    Styled.TextField {
        id: filter
        Layout.fillWidth: true
        visible: panel.section === 0
        placeholderText: qsTr("Rechercher un effet par nom ou chemin")
        Accessible.name: placeholderText
    }
    RowLayout {
        Layout.fillWidth: true
        visible: panel.section === 1 || panel.section === 2
        enabled: panel.editable
        Styled.TextField {
            id: entry
            objectName: "vst-path-entry"
            Layout.fillWidth: true
            Layout.minimumWidth: 40
            placeholderText: panel.section === 1 ? qsTr("Chemin d’un dossier") : qsTr("Chemin du module .vst3")
            Accessible.name: placeholderText
            onAccepted: panel.appendPath(text)
        }
        ActionButton {
            label: qsTr("Parcourir…")
            onClicked: panel.section === 1 ? folder.open() : file.open()
        }
        ActionButton {
            objectName: "vst-path-add"
            label: qsTr("Ajouter")
            enabled: entry.text.trim().length > 0
            onClicked: panel.appendPath(entry.text)
        }
    }
    FolderDialog { id: folder; onAccepted: entry.text = panel.client.localPath(selectedFolder) }
    FileDialog { id: file; nameFilters: [qsTr("Modules VST3 (*.vst3)")]; onAccepted: entry.text = panel.client.localPath(selectedFile) }
    Label {
        Layout.fillWidth: true
        visible: text.length > 0
        color: Theme.warn
        wrapMode: Text.Wrap
        text: panel.catalog?.error || ""
    }
    ListView {
        id: list
        objectName: "vst-catalog-rows"
        Layout.fillHeight: true
        Layout.fillWidth: true
        clip: true
        spacing: 4
        model: panel.rows()
        ScrollBar.vertical: ScrollBar {}
        Label {
            anchors.top: parent.top
            color: Theme.dim
            visible: !list.count
            text: [qsTr("Aucun effet disponible."), qsTr("Aucun dossier configuré."),
                   qsTr("Aucun module exclu."), qsTr("Aucun incident signalé.")][panel.section]
        }
        delegate: RowLayout {
            id: row
            width: list.width - 14
            required property var modelData
            ColumnLayout {
                Layout.fillWidth: true
                Label {
                    visible: text.length > 0
                    Layout.fillWidth: true
                    color: Theme.text
                    wrapMode: Text.Wrap
                    text: row.modelData.name || row.modelData.message || (row.modelData.standard ? qsTr("Dossier standard") : "")
                }
                Label {
                    Layout.fillWidth: true
                    color: Theme.dim
                    wrapMode: Text.WrapAnywhere
                    text: row.modelData.path
                }
            }
            ActionButton {
                visible: panel.section === 0
                label: qsTr("Choisir")
                enabled: panel.editable
                onClicked: panel.effectChosen(row.modelData.path)
            }
            ActionButton {
                objectName: "vst-row-action"
                visible: !row.modelData.standard && (panel.section !== 3 || /\.vst3$/i.test(row.modelData.path))
                enabled: panel.editable && !((panel.section === 0 || panel.section === 3) && panel.excluded.includes(row.modelData.path))
                label: [qsTr("Exclure"), qsTr("Retirer"), qsTr("Réautoriser"), qsTr("Exclure")][panel.section]
                onClicked: {
                    const path = row.modelData.path
                    if (panel.section === 1) panel.catalog.save(panel.directories.filter(p => p !== path), panel.excluded)
                    else if (panel.section === 2) panel.catalog.save(panel.directories, panel.excluded.filter(p => p !== path))
                    else panel.catalog.save(panel.directories, panel.excluded.concat([path]))
                }
            }
        }
    }
}
