import QtQuick
import "../../../desktop/qml/espace" as Espace
import QtQuick.Controls.Basic
import QtQuick.Layouts

Cadre {
    espace: "Atelier à panneaux"
    panneaux: [sources, mix, sheet, wave, journal]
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
                        for (const panel of panneaux) { panel.flottant = false; panel.ouvert = true }
                        for (const [zone, ordre] of [[topRow, [sources, mix, sheet]], [bottomRow, [wave, journal]]]) {
                            ordre.forEach((p, index) => {
                                if (zone.itemAt(index) !== p) echanger(p, zone.itemAt(index))
                            })
                        }
                        outer.restoreState(outer.initial); topRow.restoreState(topRow.initial); bottomRow.restoreState(bottomRow.initial)
                    }
                }
            }
        }
        Espace.Zone {
            id: outer
            property var initial
            Component.onCompleted: initial = saveState()
            Layout.fillHeight: true
            Layout.fillWidth: true
            orientation: Qt.Vertical
            Espace.Zone {
                id: topRow
                property var initial
                Component.onCompleted: initial = saveState()
                visible: transfert || Array.from(contentChildren).some(p => p.ancre)
                SplitView.minimumHeight: 88
                SplitView.fillHeight: true
                Panneau { id: sources; titre: "Sources"; attente: "Liste vide."; SplitView.preferredWidth: 190 }
                Panneau { id: mix; titre: "Console"; attente: "Aucune tranche disponible."; SplitView.fillWidth: true }
                Panneau { id: sheet; titre: "Fiche DSP"; attente: "Aucun traitement sélectionné."; disponible: showSheet.checked; SplitView.preferredWidth: 260 }
            }
            Espace.Zone {
                id: bottomRow
                property var initial
                Component.onCompleted: initial = saveState()
                visible: transfert || Array.from(contentChildren).some(p => p.ancre)
                SplitView.preferredHeight: 180
                SplitView.minimumHeight: 88
                Panneau { id: wave; titre: "Onde avant et après effets"; attente: "Aucune mesure."; SplitView.preferredWidth: 480 }
                Panneau { id: journal; titre: "Journal"; attente: "Aucun événement."; disponible: showLog.checked }
            }
        }
    }
}
