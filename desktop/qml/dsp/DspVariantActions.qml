import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import SCMixer.Theme
import "../controls"
ColumnLayout {
    required property var editor
    readonly property bool applied: !!editor.target && !!editor.selected && editor.appliedVariant?.id === editor.selectedId
    readonly property bool older: applied && (editor.appliedVariant.formula !== editor.selected.formula
        || Object.keys(editor.selected.settings || {}).some(key => editor.appliedVariant.settings?.[key] !== editor.selected.settings[key]))

    Text {
        objectName: "dsp-variant-error"
        Layout.fillWidth: true
        visible: text !== ""
        text: editor.error
        textFormat: Text.PlainText
        color: Theme.stateDangerText
        wrapMode: Text.Wrap
    }
    Text {
        Layout.fillWidth: true
        visible: text !== ""
        text: !editor.connected ? qsTr("API indisponible.") : editor.resource.pending ? qsTr("En attente du moteur…") : editor.status
        color: editor.status === qsTr("Formule vérifiée par le moteur.") ? Theme.ok : Theme.dim
        wrapMode: Text.Wrap
    }
    Text {
        Layout.fillWidth: true
        visible: editor.modified
        text: qsTr("Enregistrez le brouillon avant d’appliquer la variante.")
        color: Theme.dim
        wrapMode: Text.Wrap
    }
    ActionButton {
        visible: editor.variants.length === 0 && editor.idle
        text: qsTr("Recharger les variantes")
        onClicked: editor.resource.refresh()
    }
    Repeater {
        id: picker
        objectName: "dsp-variant-picker"
        model: editor.variants
        delegate: ActionButton {
            required property var modelData
            Layout.fillWidth: true
            checked: editor.selectedId === modelData.id
            label: modelData.name + (modelData.native ? qsTr(" · origine") : "")
            onClicked: editor.select(modelData.id)
            Accessible.description: modelData.native ? qsTr("Traitement d’origine protégé")
                : editor.appliedVariant?.id === modelData.id ? qsTr("Appliquée à %1").arg(editor.targetLabel)
                : qsTr("Variante personnelle")
        }
    }
    Text {
        Layout.fillWidth: true
        visible: !!editor.selected
        text: editor.selected ? (editor.selected.native ? qsTr("Traitement d’origine · protégé") : qsTr("Variante personnelle"))
                            + (editor.selected.def ? " · " + editor.selected.def : "") : ""
        textFormat: Text.PlainText
        color: Theme.dim
        wrapMode: Text.Wrap
    }
    Rectangle {
        visible: older
        Layout.fillWidth: true
        implicitHeight: stale.implicitHeight + Theme.graphSectionGap * 2
        radius: Theme.radiusMd
        color: Theme.cautionBg
        Text {
            id: stale
            anchors.fill: parent
            anchors.margins: Theme.graphSectionGap
            text: qsTr("%1 applique encore l’état précédent de cette variante.").arg(editor.targetLabel)
            wrapMode: Text.Wrap
            color: Theme.warn
        }
    }
    Label {
        visible: !!editor.store
        text: qsTr("Cible d’application")
        color: Theme.textSecondary
    }
    Styled.ComboBox {
        id: targetPicker
        objectName: "dsp-variant-target"
        Layout.fillWidth: true
        visible: !!editor.store
        enabled: editor.idle && count > 1
        model: editor.targets.choices
        textRole: "label"
        valueRole: "id"
        currentIndex: model.findIndex(row => row.id === editor.target)
        Accessible.name: qsTr("Cible d’application de la variante")
        onActivated: index => editor.targets.selectedId = valueAt(index)
    }
    Label {
        Layout.fillWidth: true
        visible: !editor.target
        text: editor.targets.choices.length > 1 ? qsTr("Choisissez une cible pour y appliquer la variante.")
              : qsTr("Aucune cible compatible disponible.")
        color: Theme.textSecondary
        wrapMode: Text.Wrap
    }
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 6
        ActionButton {
            objectName: "dsp-variant-copy-current"
            visible: editor.editable
            label: qsTr("Copier le traitement actif")
            enabled: editor.idle && !!editor.target
            onClicked: editor.resource.copyCurrent(editor.target)
        }
        ActionButton {
            objectName: "dsp-variant-copy-native"
            label: editor.editable ? qsTr("Dupliquer la variante") : qsTr("Créer une variante pour modifier")
            enabled: editor.idle && !!editor.selected
            onClicked: editor.resource.duplicate(editor.selectedId)
        }
        ActionButton {
            objectName: "dsp-variant-apply"
            visible: editor.editable
            label: older ? qsTr("Réappliquer à %1").arg(editor.targetLabel)
                 : editor.target ? qsTr("Appliquer à %1").arg(editor.targetLabel) : qsTr("Appliquer")
            enabled: editor.idle && !!editor.target && !!editor.selected && !editor.modified
            onClicked: editor.resource.apply(editor.selectedId, editor.target)
        }
    }
}
