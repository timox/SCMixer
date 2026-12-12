# Une carte par couloir : rapport de mise en œuvre (13 décembre 2026)

Mise en œuvre de la proposition B (`design-system/couloirs.md` § 10, consigne `carte-couloirs-b-agent.md`), lots 1 à 5, sur la branche `couloirs-carte-b` partie de `main` (`bfdc6e0`).

## Ce qui change à l'écran

| | Avant (carte commune, § 9) | Maintenant (§ 10) |
|---|---|---|
| Organisation | tous les couloirs sur une carte, en colonnes, repliés ou ouverts | **une carte par couloir**, pleine largeur ; carte d'**enchaînement** à la demande |
| Navigation | chevrons, mini-chaînes, recherche et filtres | **sélecteur « Couloir : … ▾ »** (Sources / Bus / Sorties, recherche), **◂ ▸**, **renvois cliquables** (envois et arrivées) |
| Zoom | trois comportements selon le niveau (complet, en-têtes, replié), disposition recalculée | **optique seulement** ; « Cartes : Complètes / Compactes » choisi dans l'en-tête |
| Taille | colonnes calculées sur la largeur de la fenêtre | **surface sans limite** : barres de défilement, glisser du fond |
| Blocs | positions calculées | **placement libre**, gardé par couloir ; « Ranger automatiquement » |
| Étapes fixes contournées | toutes affichées | **cachées par défaut**, pastille ambre sur le lien et compteur « n contournées masquées · Afficher » |
| Clic droit | gélule contournée seulement | **menu sur chaque objet** : étape, lien (« Insérer ici »), renvoi, couloir, bande, fond |
| Insertion | glisser depuis la bibliothèque (Rangées seulement) | **« + » au survol d'un lien**, menus « Insérer avant / après », et glisser une tuile de la bibliothèque sur un lien |
| Liste | rangées de cartes complètes | **tableau** ; « Masquer de la liste » |

## Livré par lot

| Lot | Contenu | Fichiers |
|---|---|---|
| 1 · Modèle | `laneMap` (renvois à gauche et à droite, bus vide relié directement), `mapLayout` (disposition de gauche à droite indépendante du zoom et de la fenêtre, positions enregistrées, cadres de bande qui suivent leurs nœuds), `mapLinks` (tracé et point milieu), `insertionChoices` (étapes cachées traversées, cachées ailleurs, bibliothèque à la position la plus tardive acceptée par le moteur), `insertionLinks`, `stepCounts`, `chainFrom`. Règle « étape fixe contournée cachée par défaut » dans `isHidden`, distincte du masquage explicite et de l'état audio. Les fonctions de la carte commune sont retirées. | `LaneMap.js`, `lane-map.test.mjs` |
| 2 · Carte et navigation | Carte d'un couloir (`LaneMapLane`), renvois (`LaneMapPortal`), surface et en-tête (`LaneMapCanvas`), sélecteur (`LaneSelector`), ◂ ▸, enchaînement avec ses cadres déplaçables et le lien accent entre couloirs, « Gérer les enchaînements… ». Sélection et survol ne s'effacent plus l'un l'autre. | `LaneMapLane.qml`, `LaneMapPortal.qml`, `LaneMapCanvas.qml`, `LaneSelector.qml`, `LaneView.qml` |
| 3 · Menus et insertion | Menus du § 10.6 (`LaneMapMenus`, `LaneMapMenu`, `LaneMapMenuItem`, `LaneMapMenuTitle`), action impossible grisée avec sa raison, astuce « Clic droit » jusqu'au premier menu. « + » et pastille sur les liens, « Insérer ici » (afficher une étape cachée, l'afficher et la réactiver, bibliothèque), dépôt d'une tuile de la bibliothèque sur un lien. Une étape ajoutée porte le nom de son type (P9). | `LaneMapMenus.qml` et voisins, `LaneTreatmentCard.qml`, `LaneMapPill.qml` |
| 4 · Liste, masquer, enchaînements | Liste en tableau (`LaneListTable`), « Masquer de la liste » / « Remettre dans la liste », enchaînements enregistrés. | `LaneListTable.qml`, `LaneView.qml` |
| 5 · Nettoyage | Retrait de `LaneMapGroup.qml`, de la mini-carte, des filtres, des paliers de zoom et de 13 jetons devenus inutiles (`laneMapZoomHeaders`, `laneMapZoomCollapsed`, `laneMapMini*`, `laneMapGroupWidth`…). Jetons ajoutés : renvois, écart des renvois, marge de surface, largeur des menus, délai de clic, colonnes de la liste. | `design/tokens.json`, `Theme.qml` (régénéré) |

Tout réglage de cette vue est **local à ce poste** (`Settings`, catégorie `LaneMap`) : présentation, cartes compactes, « Cacher les étapes contournées », étapes montrées ou cachées une à une, positions, enchaînements, couloirs masqués de la liste, carte ouverte. Aucun n'envoie de commande au moteur.

## Vérifications

- `node --test desktop/tests/*.mjs` : 33 réussis sur 33, dont 10 tests du modèle (`lane-map.test.mjs`).
- **Banc de la vue** (`desktop/tools/banc-couloirs/`, nouveau) : la vraie `LaneView` sous Qt 6.12 hors écran, contre le moteur simulé (10 sources, Bus batterie, répartiteur 3 bandes). Parcours vérifiés par clics simulés : menus de chaque objet, « Insérer ici », faire apparaître une étape, placement libre, sélecteur, cartes de Master et du bus, enchaînement, Liste, Rangées, insertion par menu et par glisser de la bibliothèque, retour de l'insertion par `lanes.changed`. Captures dans `rendu-application/`.
- `tst_processing.qml` : les deux tests de la carte sont réécrits (`test_laneMapOneLanePerMap`, `test_laneChangedReadsOnlyThatLane`) et un test est ajouté (`test_laneListAndChain`). Leur scénario a été rejoué sur le banc avec les mêmes données. **Ils ne tournent que dans la CI Windows** : à vérifier sur la PR.

## Écarts avec la maquette et réserves

- **Présentation « Rangées » gardée**, en troisième choix à côté de « Cartes » et « Liste ». C'est l'ancienne vue d'édition en rangées. Elle seule porte encore la colonne **Spectre** et l'**éditeur de destinations en ligne**, et les tests historiques s'appuient dessus. Elle est à retirer quand ces deux fonctions auront leur place sur la carte.
- **Actions du § 10.6 non faites**, faute de commande dans le moteur ou de sens sur une carte par couloir :
  - « Remplacer par » et « Dupliquer vers un autre couloir » ;
  - « Renommer » (aucune route de renommage) ;
  - « Isoler » (la carte montre déjà un seul couloir) ;
  - « Niveau d'envoi… » et « Fiche DSP de l'envoi ». « Régler les envois… » ouvre l'éditeur de destinations existant.
- **Déplacer une étape dans la chaîne** passe par le menu « Déplacer ▸ après … » (positions acceptées par le moteur). Le glisser d'une carte la place sur la surface sans changer l'ordre audio.
- Les coupures du répartiteur se règlent dans l'inspecteur, comme avant.

## Points ⚙ toujours ouverts

- Vrai couloir vide dans le moteur (Entrée → Mix).
- Égaliseur actif par défaut sur une source neuve.
- Saisie des coupures (« 1,5 » compte deux coupures) et limite basse.
