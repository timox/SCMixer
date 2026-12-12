# Carte des couloirs — rapport des lots 1 à 3 (12 décembre 2026)

Branche locale `couloirs-carte/lots-1-a-3`, partie de `couloirs-carte/lot-0`. Rien n'est poussé.
Décisions appliquées (rapport du lot 0) : canevas maison en Qt Quick sur le modèle de React Flow, masquage en réglages locaux, format des valeurs traité dans ce chantier.

Les trois lots sont livrés ensemble sur une seule branche, et non sur une branche chacun : `LaneView.qml` porte à la fois le pilotage par événements, la carte et la barre, si bien qu'un découpage par lot aurait produit des états intermédiaires non testés.

## Livré

| Lot | Contenu | Fichiers |
|---|---|---|
| 1 · Modèle et événements | Modèle de carte : groupes, sous-groupes de bande, nœuds typés, liens `{source, sourceHandle, target, targetHandle}`, mise à jour ciblée par couloir et disposition. `lanes.changed` relit **ce seul couloir** (`GET /api/lanes/:id`, nouveau `ProcessingResources::readLane`). Une révision déjà connue est ignorée, `NOT_FOUND` retire le couloir, et les destinations ajoutées ou retirées sont relues (champs calculés). La réponse d'une commande ne modifie plus l'affichage : elle sert au refus et à l'annulation (constats E1, E2). Les mesures ne sont plus effacées à chaque événement. | `LaneMap.js`, `LaneView.qml`, `ProcessingResources.*` |
| 2 · Carte | Groupes repliés (en-tête, entrées ou « n canaux · n envois », vumètre, M / S, mini-chaîne colorée, poignées) ou ouverts (nœuds avec le graphisme actuel des cartes, retour à la ligne, sous-groupes de bande en pointillé avec onglet numéroté, poignées numérotées sur le répartiteur et la somme, nœud Sortie). Liens fins à coudes arrondis, pointillés à travers une étape contournée, sous les nœuds. Gélule ambre pour une étape contournée, avec le menu « Réactiver », « Masquer » / « Afficher ». | `LaneMapCanvas.qml`, `LaneMapGroup.qml`, `LaneMapPill.qml`, `LaneTreatmentCard.qml` |
| 2 · Deux états | `bypass` (moteur) et `hidden` (réglage local `LaneMap/hidden`) sont distincts. « Masquer » n'existe que sur une étape contournée et n'envoie aucune commande. Une étape redevenue active réapparaît et son masquage est oublié. Le compteur « n masquées » dans l'en-tête les montre le temps de la consultation, et la barre propose « Afficher les étapes masquées ». « Inactif » et « Activer » sont retirés des couloirs (C3). | idem |
| 3 · Échelle | Barre en une rangée : bascule Carte / Liste, recherche, filtres Tous / Avec traitements / Muets / solo avec leur compte, Bibliothèque, Inspecteur, Annuler. Groupes repliés par défaut (état d'ouverture en réglages locaux), sources sur trois colonnes, bus et sorties à droite, carte « Sorties physiques ». Envois tracés pour le seul groupe sélectionné ou survolé. Zoom en bas à gauche (−, %, +, Ajuster, Tout replier), mini-carte en bas à droite. Zoom sémantique : en-têtes seuls sous 70 %, groupes repliés sous 50 %. « Liste » rend la présentation en rangées existante, avec toutes ses fonctions. | `LaneView.qml`, `LaneMapCanvas.qml` |
| Format | Virgule décimale dans `formatValue` (« 1,20 kHz », « -3,50 dB »). Le gain d'entrée passe en dB par un indice d'affichage du **moteur** (`input.gain`, `sig * gain` dans `source-defs.scd`), et non par une déduction de la vue. | `ValueFormat.js`, `descriptors.js` |

## Jetons ajoutés

Trente-deux jetons `laneMap*` dans `desktop/design/tokens.json` (famille `size`). `Theme.qml` a été régénéré par `gen-theme.mjs`. Ils fixent les dimensions des groupes, des gélules, des poignées, des liens, des seuils de zoom et de la mini-carte. Les couleurs n'utilisent que des jetons existants (`bypass`, `bypassFaint`, `textDisabled`, `accent`, `band*`, `catPlugin`, etc.). Aucun style n'est écrit en dur, à l'exception du motif de pointillé `[3, 3]`, repris de `LaneCanvasLinks.qml`.

## Vérifications

- `node --test desktop/tests/*.mjs` : 33/33, dont 11 tests du modèle (`lane-map.test.mjs`). Ils couvrent une chaîne sans traitement, 2 et 3 bandes, un redécoupage de niveau 2, le sélecteur A/B et le bus, la distinction contourné / masqué, une révision connue, un groupe intact, la suppression d'une bande, 30 sources, le retour à la ligne et l'ajustement.
- `tst_processing.qml` : 68/68. Le faux moteur annonce désormais `lanes.changed` après une commande acceptée, comme `#commitSession`, et sert `readLane`. Deux tests sont nouveaux : la carte (groupes, bandes, poignées, gélule, masquage sans commande moteur, réapparition) et la relecture d'un seul couloir (révision connue ignorée, autres groupes conservés, filtres, couloir retiré).
- Suite QML complète : 307 réussis et 7 échecs, dont 6 identiques sur `couloirs-carte/lot-0` recompilé (`tst_parcours` ×2, `tst_presets_engine`, `tst_sourcepairs` ×2, `tst_vstcatalog`). Le 7e est corrigé ci-dessus.
- `engine/` : `npm test` 504/504, lint et Prettier sans écart. clang-format sans écart sur `ProcessingResources.*`.
- Captures hors écran (30 sources à 60 %, Master ouvert à 100 %) comparées aux deux maquettes. La disposition correspond. Le rendu des polices n'est pas disponible hors écran.

## Reste à faire ou à décider

1. **Essai avec le vrai moteur** : la carte n'a pas été ouverte dans l'application avec SuperCollider, et la mesure de performance à 30 sources n'est pas faite.
2. Sur la carte, **le réordonnancement par glisser** et **l'insertion depuis la Bibliothèque par glisser** restent dans la présentation « Liste ». La « Liste » n'est pas encore la variante accordéon de la maquette.
3. **Fixtures Qt** : `export-fixtures.mjs` produit un écart antérieur à ce chantier (SynthDef de sortie, `openInputChannels`). Elles n'ont pas été régénérées, pour ne pas mêler ces changements.
4. **Format** : d'autres vues formatent encore elles-mêmes avec un point (`MasterOverview`, `ResponsePanel`, `EqPage`, `LimiterPage`, `CompressorView`, `BenchPanel`, `RecordBar`, `EngineTab`). `pitch.level` et `pitch.blend` n'ont pas d'indice d'affichage.
5. **C8 (coupure à 0–10 Hz)** : la saisie des coupures reste à protéger (« 1,5 » y vaut deux coupures). La limite basse des coupures est un choix audio à soumettre (AGENTS.md).
6. **Pilotage par événements hors couloirs** : V7 (RoutingTab relu à chaque `stateChanged`) et le relevé de spectre toutes les 180 ms (`StageSpectrumProbe`) sont inchangés.
7. La barre d'état de la maquette (comptes et légende Active / Contournée / VST3) n'est pas faite : elle relève de la fenêtre principale.
