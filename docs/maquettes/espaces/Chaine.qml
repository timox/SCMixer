import QtQuick
import "../../../desktop/qml/espace" as Espace
import QtQuick.Controls.Basic

Cadre {
    espace: "Édition de la chaîne"
    panneaux: [sources, etages, edition, onde, reponse]
    Espace.Zone {
        anchors.fill: parent
        anchors.margins: 6
        Espace.Zone {
            orientation: Qt.Vertical
            visible: transfert || Array.from(contentChildren).some(p => p.ancre)
            SplitView.preferredWidth: 265
            SplitView.minimumWidth: 190
            Panneau { id: sources; titre: "Sources et sorties"; attente: "Aucune source disponible."; SplitView.preferredHeight: 200 }
            Panneau { id: etages; titre: "Étages dans l’ordre du signal"; attente: "Sélectionnez une source." }
        }
        Espace.Zone {
            orientation: Qt.Vertical
            visible: transfert || Array.from(contentChildren).some(p => p.ancre)
            SplitView.fillWidth: true
            SplitView.minimumWidth: 190
            Panneau { id: edition; titre: "Traitement sélectionné"; attente: "Les paramètres et leur fiche DSP apparaîtront ici."; SplitView.fillHeight: true }
            Panneau { id: onde; titre: "Onde avant et après effets"; attente: "Aucune mesure."; SplitView.preferredHeight: 160 }
            Panneau { id: reponse; titre: "Réponse en fréquence"; attente: "Aucun traitement sélectionné."; ouvert: false }
        }
    }
}
