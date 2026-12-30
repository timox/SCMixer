import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Theme
import "../controls"

// Navigation de la barre unique : sélecteur des espaces enregistrés, puis les familles en contrôle
// segmenté (liste déroulante si la place manque). Le menu des panneaux est ouvert par le bouton Réglages.
RowLayout {
    id: bar
    required property var mixer
    property bool circuitOpen: false
    signal auditionSettingsRequested()
    signal circuitPageRequested(int index)
    readonly property alias panneauxMenu: menu
    readonly property var familles: mixer.familles.map(f => f.label)
    readonly property int famille: mixer.personnel ? -1 : mixer.onglet
    spacing: Theme.space2

    ActionButton {
        id: appButton
        objectName: "app-menu-button"
        size: "standard"
        text: qsTr("SCMixer ▾")
        Accessible.name: qsTr("Menu de l’application")
        onClicked: appMenu.popup(appButton, 0, appButton.height)
        Styled.Menu {
            id: appMenu
            objectName: "app-menu"
            MenuItem {
                objectName: "app-quit"
                text: qsTr("Quitter…  Ctrl+Q")
                onTriggered: bar.mixer.askQuit()
            }
        }
    }
    ActionButton {
        id: selecteur
        visible: !bar.circuitOpen
        objectName: "workspace-selector"
        size: "standard"
        Layout.minimumWidth: 0
        Layout.maximumWidth: implicitWidth
        Layout.fillWidth: true
        text: qsTr("Espace : %1 ▾").arg(bar.mixer.personnel ? bar.mixer.onglets[bar.mixer.onglet] : qsTr("par défaut"))
        Accessible.name: qsTr("Espace de travail enregistré")
        Accessible.description: text
        onClicked: espaces.popup(selecteur, 0, selecteur.height)
        Styled.Menu {
            id: espaces
            objectName: "workspace-menu"
            MenuItem {
                objectName: "workspace-create"
                text: qsTr("Créer un espace…")
                onTriggered: Qt.callLater(editor.preparer, false)
            }
            MenuItem {
                visible: bar.mixer.personnel
                height: visible ? implicitHeight : 0
                text: qsTr("Configurer cet espace…")
                onTriggered: Qt.callLater(editor.preparer, true)
            }
            MenuItem {
                visible: !!bar.mixer.erreurEspaces
                height: visible ? implicitHeight : 0
                text: qsTr("Recharger les espaces enregistrés")
                onTriggered: bar.mixer.chargerEspaces()
            }
            MenuSeparator { visible: bar.mixer.personnalisations.length > 0; height: visible ? implicitHeight : 0 }
            Instantiator {
                model: bar.mixer.personnalisations
                // Après les commandes : « Créer un espace… » reste en tête même avec beaucoup d’espaces.
                onObjectAdded: (i, item) => espaces.addItem(item)
                onObjectRemoved: (i, item) => espaces.removeItem(item)
                MenuItem {
                    required property var modelData
                    required property int index
                    text: modelData.nom
                    checkable: true
                    checked: bar.mixer.onglet === bar.mixer.familles.length + index
                    onTriggered: bar.mixer.choisir(bar.mixer.familles.length + index)
                }
            }
        }
    }
    Rectangle { implicitWidth: 1; implicitHeight: Theme.segmentedHeight - Theme.space2; color: Theme.borderHairline }
    SegmentedControl {
        visible: bar.circuitOpen
        accessibleName: qsTr("Circuit ouvert")
        model: [qsTr("Circuit"), qsTr("Session")]
        currentIndex: bar.mixer.familleCourante === Theme.session.label ? 1 : 0
        onActivated: index => bar.circuitPageRequested(index)
    }
    Item { visible: bar.circuitOpen; Layout.fillWidth: true }
    Item {
        id: zone
        visible: !bar.circuitOpen
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        implicitHeight: Theme.controlHeight
        implicitWidth: tabs.implicitWidth
        readonly property bool large: width >= tabs.implicitWidth
        SegmentedControl {
            id: tabs
            visible: zone.large
            anchors.verticalCenter: parent.verticalCenter
            accessibleName: qsTr("Espaces de travail")
            model: bar.familles
            currentIndex: bar.famille
            onActivated: index => bar.mixer.choisir(index)
        }
        Styled.ComboBox {
            visible: !zone.large
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, zone.width)
            Accessible.name: qsTr("Espace de travail")
            model: bar.familles
            currentIndex: bar.famille
            displayText: currentIndex < 0 ? qsTr("Famille…") : currentText
            onActivated: index => bar.mixer.choisir(index)
        }
    }
    Styled.Menu {
        id: menu
        objectName: "panel-menu"
        MenuSeparator {}
        MenuItem {
            objectName: "audition-settings"
            text: qsTr("Écoute VST3…")
            onTriggered: bar.auditionSettingsRequested()
        }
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
