import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

Cadre {
    espace: "Atelier à panneaux"
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12
        spacing: 10
        Button {
            id: display
            text: "Affichage  ▾"
            onClicked: menu.open()
            Menu {
                id: menu
                objectName: "displayMenu"
                popupType: Popup.Item
                y: parent.height
                MenuItem { text: "Afficher le journal"; checkable: true; checked: true; id: showLog }
                MenuItem { text: "Afficher la fiche DSP"; checkable: true; checked: true; id: showSheet }
                MenuItem {
                    text: "Rétablir la disposition"
                    onTriggered: {
                        showLog.checked = true
                        showSheet.checked = true
                        for (const panel of [sources, mix, sheet, wave, journal]) panel.ouvert = true
                    }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Panneau { id: sources; titre: "Sources"; attente: "Liste vide."; Layout.preferredWidth: 170; Layout.fillWidth: false }
            Panneau { id: mix; titre: "Console"; attente: "Aucune tranche disponible." }
            Panneau { id: sheet; titre: "Fiche DSP"; attente: "Aucun traitement sélectionné."; visible: showSheet.checked; Layout.preferredWidth: 235; Layout.fillWidth: false }
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 180
            Panneau { id: wave; titre: "Onde avant et après effets"; attente: "Aucune mesure." }
            Panneau { id: journal; titre: "Journal"; attente: "Aucun événement."; visible: showLog.checked }
        }
    }
}
