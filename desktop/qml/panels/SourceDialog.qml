import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../controls"
import SCMixer.Theme

Popup {
    id: dialog
    required property var resource
    property int revision: 0
    property bool pending: false
    property var source: null           // null : création
    readonly property string sourceId: source ? source.id : ""
    property string errorText: ""
    property bool confirmDelete: false

    modal: true
    focus: true
    padding: 14
    width: 360
    closePolicy: Popup.CloseOnEscape

    function openFor(s) {
        ++revision;
        pending = false;
        source = s;
        nameField.text = s ? s.name : "";
        firstField.text = s ? String(s.firstChannel) : "";
        widthField.text = s ? String(s.width) : "";
        errorText = "";
        confirmDelete = false;
        open();
    }
    function submit(removing = false) {
        if (!resource || pending) return;
        errorText = "";
        pending = true;
        const request = ++revision;
        const finish = (ok, message) => {
            if (request !== revision) return;
            pending = false;
            if (ok) close();
            else errorText = message;
        };
        if (removing) resource.remove(sourceId, dialog, finish);
        else resource.save(sourceId, {name: nameField.text, firstChannel: parseInt(firstField.text), width: parseInt(widthField.text)}, dialog, finish);
    }

    background: Rectangle { color: Theme.panel; radius: Theme.radiusXl; border.color: Theme.line }

    contentItem: ColumnLayout {
        spacing: 8
        Text {
            text: dialog.source ? "Modifier " + dialog.source.id : "Nouvelle source"
            color: Theme.text
            font.pixelSize: Theme.fontTab
            font.bold: true
        }
        Label { text: qsTr("Nom de la source"); color: Theme.dim }
        Styled.TextField { id: nameField; objectName: "field-name"; Layout.fillWidth: true }
        Label { text: qsTr("Canaux d’entrée"); color: Theme.text; font.bold: true }
        GridLayout {
            Layout.fillWidth: true
            columns: 2
            columnSpacing: 10
            Label { text: "Premier canal"; color: Theme.dim }
            Styled.TextField { id: firstField; objectName: "field-first"; Layout.fillWidth: true; validator: RegularExpressionValidator { regularExpression: /[0-9]{1,3}/ } }
            Label { text: "Largeur (canaux)"; color: Theme.dim }
            Styled.TextField { id: widthField; objectName: "field-width"; Layout.fillWidth: true; validator: RegularExpressionValidator { regularExpression: /[0-9]{1,3}/ } }
        }
        ErrorBanner { Layout.fillWidth: true; text: dialog.errorText; onDismissed: dialog.errorText = "" }
        RowLayout {
            Layout.fillWidth: true
            Toggle {
                visible: dialog.source !== null
                label: dialog.confirmDelete ? "Confirmer la suppression" : "Supprimer"
                onColor: Theme.mute
                checked: dialog.confirmDelete
                onToggled: {
                    if (dialog.confirmDelete)
                        dialog.submit(true);
                    else
                        dialog.confirmDelete = true;
                }
            }
            Item { Layout.fillWidth: true }
            Toggle { label: "Annuler"; onToggled: dialog.close() }
            Toggle { objectName: "button-submit"; label: dialog.source ? "Enregistrer" : "Créer"; onToggled: dialog.submit() }
        }
    }
}
