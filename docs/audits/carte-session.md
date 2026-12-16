# Carte de session · vérification préalable

Base `ee9a350`. Références consultées dans les rendus CarteCouloirsEnsemble et CarteCouloirsDetail, le guide de la carte et les règles des panneaux. Banc Qt 6.12 hors écran, scénario de démonstration de dix entrées, un transit et deux sorties. Le parcours demandé remplace le choix de présentation du § 10.

| Point | Verdict avant modification | Preuve |
|---|---|---|
| C1, C4, C5 | Ancienne disposition en rangées absente | LaneMapCanvas.qml, LaneMapLane.qml et capture initiale du banc, trajet Kick de gauche à droite |
| C2, C3, C9, C10 | Cartes et deux barres visibles, badge SC répété. Le nombre de boutons dépend des étapes. | Banc, LaneTreatmentCard.qml et LaneView.qml |
| C6 | Deux envois distincts visibles sur Kick, dont Cue coupé | Banc et LaneMapPortal.qml |
| C7, C8 | Valeurs historiques non reproduites dans ce cadrage. Aucun changement de format ni de bornes | LaneLibrary.qml et Theme.qml |
| C11 | Infirmé pour la carte actuelle | LaneView.qml, setHidden vérifie le contournement |
| E1, E2 | Lecture ciblée et réponse de commande distinctes | LaneView.qml, laneChanged et mutate |
| E3, E4 | Hors périmètre du cadrage. Aucune modification du client TimoxVasio | ProcessingWorkspace.qml et timoxvasio-client.js |

Décision favorable à une carte unique. Conserver l’identité du panneau, les ressources événementielles, les réglages spécialisés et les positions locales. Aucun nouvel appel audio pour naviguer. Les mesures de cadence à trente sources sur la cible Windows restent à réaliser.
