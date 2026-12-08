import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Theme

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
        TabBar {
            visible: bar.width >= Theme.graphCompactWidth
            id: tabs
            Layout.fillWidth: true
            Layout.fillHeight: true
            currentIndex: bar.mixer.onglet
            background: Item {}
            Repeater {
                model: bar.mixer.onglets
                TabButton {
                    required property string modelData
                    required property int index
                    width: implicitWidth
                    text: modelData
                    checked: index === bar.mixer.onglet
                    horizontalPadding: 17
                    onClicked: bar.mixer.choisir(index)
                    Keys.onRightPressed: naviguer(1)
                    Keys.onLeftPressed: naviguer(-1)
                    function naviguer(pas) {
                        const cible = (index + pas + tabs.count) % tabs.count
                        bar.mixer.choisir(cible)
                        tabs.itemAt(cible).forceActiveFocus(Qt.TabFocusReason)
                    }
                    contentItem: Label {
                        text: parent.text
                        font.pixelSize: Theme.fontTitle
                        color: parent.checked ? Theme.bgPanel : Theme.textSecondary
                        font.weight: parent.checked ? Font.DemiBold : Font.Normal
                        verticalAlignment: Text.AlignVCenter
                    }
                    background: Rectangle {
                        radius: Theme.radiusControl
                        color: parent.checked ? Theme.accent : parent.hovered ? Theme.bgSurface : "transparent"
                        border.width: parent.visualFocus ? 2 : 0
                        border.color: parent.visualFocus ? Theme.textPrimary : "transparent"
                    }
                }
            }
        }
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

    Dialog {
        id: editor
        objectName: "workspace-editor"
        popupType: Popup.Item
        parent: Overlay.overlay
        anchors.centerIn: parent
        modal: true
        width: Math.min(460, parent.width - 24)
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
            Button {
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
                                CheckBox {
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
        footer: DialogButtonBox {
            Button {
                visible: editor.modifier
                text: "Supprimer cet espace…"
                onClicked: confirmation.open()
            }
            Button { text: "Annuler"; onClicked: editor.reject() }
            Button {
                text: editor.modifier ? "Enregistrer" : "Créer"
                enabled: nameField.text.trim().length > 0 && editor.selection.length > 0
                         && !editor.nomPris
                onClicked: if (bar.mixer.configurer(nameField.text, editor.selection, editor.modifier)) editor.accept()
            }
        }
    }

    Dialog {
        id: confirmation
        popupType: Popup.Item
        implicitWidth: 360
        width: Math.min(implicitWidth, parent.width - 24)
        parent: Overlay.overlay
        anchors.centerIn: parent
        modal: true
        title: "Supprimer cet espace ?"
        standardButtons: Dialog.Yes | Dialog.Cancel
        Label { text: bar.mixer.onglets[bar.mixer.onglet] || "" }
        onAccepted: {
            if (bar.mixer.supprimerEspace()) editor.close()
        }
    }
}
