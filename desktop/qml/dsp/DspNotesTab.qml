import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import SCMixer.Settings
import SCMixer.Theme

ColumnLayout {
    id: tab
    required property var sheet
    readonly property string noteKey: NotesStore.key(sheet.stageRef)
    readonly property url location: sheet.notesLocation
    readonly property bool hasNote: editor.text.length > 0
    property bool saved: true
    function reload() {
        const note = NotesStore.read(sheet.notesLocation, sheet.stageRef)
        editor.loading = true
        if (editor.text !== note) editor.text = note
        editor.loading = false
        saved = true
    }
    onNoteKeyChanged: if (editor && !editor.loading) reload()
    onLocationChanged: if (editor && !editor.loading) reload()
    Connections {
        target: NotesStore
        function onChanged(location, key) {
            if (String(location) === String(tab.sheet.notesLocation) && key === tab.noteKey) tab.reload()
        }
    }
    ScrollView {
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        TextArea {
            id: editor
            objectName: "dsp-note-editor"
            property bool loading: true
            wrapMode: TextEdit.Wrap
            placeholderText: qsTr("Note personnelle pour ce traitement et ce modèle")
            Accessible.name: qsTr("Note personnelle")
            color: Theme.textPrimary
            background: Rectangle { color: Theme.bgPanel; radius: Theme.radiusControl; border.color: Theme.borderStrong }
            Component.onCompleted: tab.reload()
            onTextChanged: if (!loading) tab.saved = NotesStore.write(tab.sheet.notesLocation, tab.sheet.stageRef, text)
        }
    }
    Label {
        Layout.fillWidth: true
        text: tab.saved ? qsTr("Notes locales à ce poste, par étage · Enregistré") : qsTr("Échec de l’enregistrement de la note sur ce poste")
        color: tab.saved ? Theme.textSecondary : Theme.stateDangerText
        wrapMode: Text.Wrap
    }
}
