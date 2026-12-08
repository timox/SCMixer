import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Theme
import "../controls"

ToolBar {
    id: bar
    required property var mixer
    implicitHeight: 48
    background: Rectangle { color: Theme.bgPanel }
    RowLayout {
        anchors.fill: parent
        anchors.margins: 3
        Styled.ComboBox {
            visible: bar.width < Theme.graphCompactWidth
            Layout.fillWidth: true
            Accessible.name: qsTr("Espace de travail")
            model: bar.mixer.onglets
            currentIndex: bar.mixer.onglet
            onActivated: index => bar.mixer.choisir(index)
        }
        SegmentedControl {
            id: tabs
            visible: bar.width >= Theme.graphCompactWidth
            Layout.fillWidth: true
            Layout.maximumWidth: implicitWidth
            accessibleName: qsTr("Espaces de travail")
            model: bar.mixer.onglets
            currentIndex: bar.mixer.onglet
            onActivated: index => bar.mixer.choisir(index)
        }
        Item { Layout.fillWidth: true; visible: tabs.visible }
        CommandePanneau {
            text: "+"
            Accessible.name: "Créer un espace"
            Styled.ToolTip.text: Accessible.name
            Styled.ToolTip.visible: hovered || visualFocus
            onClicked: editor.preparer(false)
        }
        CommandePanneau {
            id: options
            text: "Panneaux ▾"
            onClicked: menu.open()
            Styled.Menu {
                id: menu
                y: parent.height
                Instantiator {
                    model: bar.mixer.membres
                    onObjectAdded: (i, item) => menu.insertItem(i, item)
                    onObjectRemoved: (i, item) => menu.removeItem(item)
                    MenuItem {
                        required property Panneau modelData
                        text: modelData.titreMenu
                        checkable: true
                        checked: modelData.ouvert
                        onTriggered: modelData.ouvert = !modelData.ouvert
                    }
                }
                MenuItem {
                    visible: !!bar.mixer.erreurEspaces
                    height: visible ? implicitHeight : 0
                    text: "Recharger les espaces enregistrés"
                    onTriggered: bar.mixer.chargerEspaces()
                }
                MenuItem {
                    visible: bar.mixer.personnel
                    height: visible ? implicitHeight : 0
                    text: "Configurer cet espace…"
                    onTriggered: editor.preparer(true)
                }
            }
        }
    }

    Styled.Dialog {
        id: editor
        objectName: "workspace-editor"
        popupType: Popup.Item
        parent: Overlay.overlay
        anchors.centerIn: parent
        height: Math.min(560, parent.height - 24)
        property bool modifier: false
        property var selection: []
        readonly property bool nomPris: bar.mixer.onglets.some((nom, i) =>
            nom.toLowerCase() === nameField.text.trim().toLowerCase() && !(modifier && i === bar.mixer.onglet))
        title: modifier ? "Configurer l’espace" : "Créer un espace"
        function preparer(changer) {
            modifier = changer
            nameField.text = changer ? bar.mixer.onglets[bar.mixer.onglet] : ""
            selection = changer ? bar.mixer.membres.map(p => p.objectName) : []
            open()
            nameField.forceActiveFocus()
        }
        contentItem: ColumnLayout {
            Label {
                Layout.fillWidth: true
                visible: text.length > 0
                color: Theme.warn
                text: bar.mixer.erreurEspaces
                wrapMode: Text.Wrap
            }
            ActionButton {
                visible: !!bar.mixer.erreurEspaces
                text: "Recharger les espaces enregistrés"
                onClicked: {
                    bar.mixer.chargerEspaces()
                    if (!bar.mixer.erreurEspaces) editor.close()
                }
            }
            Styled.TextField {
                id: nameField
                Layout.fillWidth: true
                placeholderText: "Nom de l’espace"
                Accessible.name: placeholderText
                Accessible.description: editor.nomPris ? avertissement.text : ""
            }
            Label {
                id: avertissement
                visible: editor.nomPris || !editor.selection.length
                text: editor.nomPris ? "Ce nom est déjà utilisé." : "Sélectionnez au moins un panneau."
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            }
            ScrollView {
                Layout.fillHeight: true
                Layout.fillWidth: true
                clip: true
                Column {
                    Repeater {
                        model: bar.mixer.familles
                        Column {
                            id: group
                            required property var modelData
                            Label { text: group.modelData.label; color: group.modelData.color; font.weight: Font.DemiBold }
                            Repeater {
                                model: bar.mixer.panneaux.filter(p => p.famille.label === group.modelData.label)
                                Styled.CheckBox {
                                    required property Panneau modelData
                                    text: modelData.titreMenu
                                    checked: editor.selection.includes(modelData.objectName)
                                    onClicked: editor.selection = checked
                                        ? editor.selection.concat([modelData.objectName])
                                        : editor.selection.filter(k => k !== modelData.objectName)
                                }
                            }
                        }
                    }
                }
            }
        }
        footer: Styled.DialogButtonBox {
            leading: ActionButton {
                visible: editor.modifier
                variant: "danger"
                text: "Supprimer cet espace…"
                onClicked: confirmation.open()
            }
            ActionButton { text: "Annuler"; onClicked: editor.reject() }
            ActionButton {
                variant: "primary"
                text: editor.modifier ? "Enregistrer" : "Créer"
                enabled: nameField.text.trim().length > 0 && editor.selection.length > 0
                         && !editor.nomPris
                onClicked: if (bar.mixer.configurer(nameField.text, editor.selection, editor.modifier)) editor.accept()
            }
        }
    }

    Styled.Dialog {
        id: confirmation
        popupType: Popup.Item
        parent: Overlay.overlay
        anchors.centerIn: parent
        title: "Supprimer cet espace ?"
        Label { text: bar.mixer.onglets[bar.mixer.onglet] || ""; color: Theme.textPrimary }
        footer: Styled.DialogButtonBox {
            ActionButton { text: qsTr("Annuler"); DialogButtonBox.buttonRole: DialogButtonBox.RejectRole }
            ActionButton { variant: "danger"; text: qsTr("Supprimer"); DialogButtonBox.buttonRole: DialogButtonBox.AcceptRole }
        }
        onAccepted: {
            if (bar.mixer.supprimerEspace()) editor.close()
        }
    }
}
