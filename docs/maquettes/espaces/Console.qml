import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

Cadre {
    espace: "Console et inspecteur"
    RowLayout {
        anchors.fill: parent
        anchors.margins: 12
        spacing: 10
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Panneau { titre: "Tranches de sources"; attente: "Les sources apparaîtront ici." }
            Panneau { titre: "Sorties · Master et Cue"; attente: "Aucune sortie disponible."; Layout.maximumHeight: 150 }
        }
        ColumnLayout {
            Layout.fillWidth: false
            Layout.preferredWidth: 290
            Layout.fillHeight: true
            Panneau { titre: "Source sélectionnée"; attente: "Sélectionnez une tranche pour afficher ses réglages." }
            Panneau { titre: "Chaîne de traitements"; attente: "Aucune source sélectionnée." }
            Panneau { titre: "Fiche DSP"; attente: "Sélectionnez un traitement."; ouvert: false }
        }
    }
}
