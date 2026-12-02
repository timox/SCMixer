import QtQuick
import "../../../desktop/qml/espace" as Espace
import QtQuick.Controls.Basic

Cadre {
    espace: "Console et inspecteur"
    panneaux: [sources, sorties, cible, chaine, fiche]
    Espace.Zone {
        anchors.fill: parent
        anchors.margins: 6
        Espace.Zone {
            orientation: Qt.Vertical
            visible: transfert || Array.from(contentChildren).some(p => p.ancre)
            SplitView.fillWidth: true
            SplitView.minimumWidth: 190
            Panneau { id: sources; titre: "Tranches de sources"; attente: "Les sources apparaîtront ici."; SplitView.fillHeight: true }
            Panneau { id: sorties; titre: "Sorties · Master et Cue"; attente: "Aucune sortie disponible."; SplitView.preferredHeight: 150 }
        }
        Espace.Zone {
            orientation: Qt.Vertical
            visible: transfert || Array.from(contentChildren).some(p => p.ancre)
            SplitView.preferredWidth: 330
            SplitView.minimumWidth: 190
            Panneau { id: cible; titre: "Source sélectionnée"; attente: "Sélectionnez une tranche pour afficher ses réglages."; SplitView.fillHeight: true }
            Panneau { id: chaine; titre: "Chaîne de traitements"; attente: "Aucune source sélectionnée."; SplitView.preferredHeight: 220 }
            Panneau { id: fiche; titre: "Fiche DSP"; attente: "Sélectionnez un traitement."; ouvert: false }
        }
    }
}
