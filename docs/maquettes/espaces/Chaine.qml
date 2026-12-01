import QtQuick
import QtQuick.Layouts

Cadre {
    espace: "Édition de la chaîne"
    RowLayout {
        anchors.fill: parent
        anchors.margins: 12
        spacing: 10
        ColumnLayout {
            Layout.fillWidth: false
            Layout.preferredWidth: 220
            Layout.fillHeight: true
            Panneau { titre: "Sources et sorties"; attente: "Aucune source disponible." }
            Panneau { titre: "Étages dans l’ordre du signal"; attente: "Sélectionnez une source." }
        }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Panneau { titre: "Traitement sélectionné"; attente: "Les paramètres et leur fiche DSP apparaîtront ici." }
            Panneau { titre: "Onde avant et après effets"; attente: "Aucune mesure."; Layout.maximumHeight: 160 }
            Panneau { titre: "Réponse en fréquence"; attente: "Aucun traitement sélectionné."; ouvert: false }
        }
    }
}
