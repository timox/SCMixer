# Carte des couloirs · rapport du lot 0 (vérification)

Consigne : `assets/design-system/consignes-agents/carte-couloirs-agent.md`. Code examiné : `main@5c5fc7c` (base de `design/carte-couloirs`). Rien n'a été modifié dans le code.

## ⚙ Points qui demandent une décision de l'utilisateur

| Point | Constat | Options |
|---|---|---|
| Moteur de graphe QML | Voir la comparaison en fin de rapport. | QuickQanava ou canevas maison. |
| Disposition automatique | `LanePresentation.scene()` fait déjà une disposition en grille (colonnes, retour à la ligne, boîtes de bande). | Algorithme maison par couches (groupe → répartiteur → bandes côte à côte → somme), ou bibliothèque de mise en page. Proposition : maison, la topologie est un arbre série/parallèle, pas un graphe quelconque. |
| C8 · coupure à 10 Hz | Vérifié : saisie acceptée sans garde-fou (détail ci-dessous). | Corriger côté client (unité, format français, borne basse) et/ou côté moteur (borne basse de coupure). |
| C7 · dB et virgule | `ValueFormat.js` utilise `toFixed` : point décimal partout. 15 appels de `Theme.formatValue` dans 11 fichiers QML/JS. | Corriger le formatage commun (touche toute l'application) ou seulement la carte. |
| Où garder l'état « masqué » | Aucun état masqué n'existe aujourd'hui (C11). | Réglages locaux de la vue (propre au poste) ou champ de session sans effet audio (suit les presets). |
| Étendue hors carte (C11) | « Inactif » sert d'état audio ou de libellé dans 9 fichiers (liste en C11). | Ce chantier ne corrige que la carte. |
| Lecture d'un seul couloir | **Pas de route à ajouter** : `GET /api/lanes/:id` existe (`engine/src/api/routes/lanes.js:372`). | — |
| E4 · TimoxVasio | Interrogation à 250 ms confirmée. Hors chantier. | Voir `pilotage-evenements/rapport-lot-0.md`, V11. |

## Constats

| # | Résultat | Preuve |
|---|---|---|
| C1 | **Vérifié**, avec une nuance. `scene()` passe à la ligne quand `column === columns` (`desktop/qml/panels/LanePresentation.js:111`). Le lien de retour est une courbe de Bézier entre la dernière carte d'une rangée et la première de la suivante, donc en diagonale (`LaneCanvasLinks.qml:76-83`). Il n'est pointillé que si l'étape de départ est contournée (`LaneCanvasLinks.qml:71`). | code |
| C2 | **Vérifié** pour l'écart avec le § 4. Les cartes mesurent **200 × 132 px** (`Theme.qml:218-219` : `laneCardWidth` 200, `laneCardHeight` 132), avec deux réglages (`LaneTreatmentCard.qml:58`) et trois éléments en pied : badge d'état, Contourner, Fiche (l. 201-230). Le § 4 prévoit une largeur de 126 px. Les « environ 200 px » correspondent à la largeur, pas à la hauteur. | code |
| C3 | **Vérifié.** « Inactif » l. 60 et 203, « Activer » / « Activer %1 » l. 215-216 de `LaneTreatmentCard.qml`, à côté de « Contourner ». | code |
| C4 | **Vérifié** (code). Chaque bande est une boîte (`Rectangle` bordé de la couleur de bande) qui charge récursivement un `LaneRow` (`LaneRow.qml:329-372`). Les boîtes sont placées côte à côte sous le répartiteur par `scene()` (l. 118-129). La somme, étape suivante du parent, se place sous les boîtes. La position « sous la barre d'aide » reste à confirmer sur capture. | code |
| C5 | **Vérifié.** Lien coloré selon le rôle de bande (`Theme[owner.role]`) et pointillé pour une étape contournée (`LaneCanvasLinks.qml:59` et `71`). Les boîtes de bande portent aussi la couleur de bande (`LaneRow.qml:342-345`). | code |
| C6 | **Vérifié, explication trouvée.** Une destination muette est **barrée** volontairement (audit V-12, `LaneRow.qml:450-456`). Le lien « Mix » aboutit donc à l'envoi muet vers Cue. Ce n'est pas un défaut, mais le § 9.3 doit dire comment dessiner un envoi muet. | code |
| C7 | **Vérifié.** `formatValue` utilise `Number.toFixed` (`desktop/qml/theme/ValueFormat.js:6-10`), d'où le point décimal. Les gains linéaires (`gain`, `volume`, `mul` = 1) s'affichent tels quels quand le descripteur n'a pas d'unité dB (`LaneView.qml:418`). | code |
| C8 | **Vérifié : saisie utilisateur acceptée sans garde-fou.** La session enregistrée (`%LOCALAPPDATA%\SCMixer\session.json`, 12 déc. 00:25) contient un répartiteur Master à bandes `[0, 10]` et `[10, 24000]`. Le moteur met 1 000 Hz par défaut pour 2 bandes (`lane-steps.js:131-137`). Le client n'envoie `bands` que si des coupures ont été saisies (`LaneView.qml:345-348`). Le 10 vient donc d'une saisie : champ « Coupures en Hz » de la bibliothèque (`LaneLibrary.qml:216-223`) ou « Ajouter la coupure » de l'inspecteur (`LaneStepInspector.qml:150-167`). Les deux acceptent 10 Hz, puisque la borne basse vaut 0 (`cutLimits.min: 0`). Risque supplémentaire : dans la bibliothèque, la virgule sépare les coupures. « 1,5 » (1,5 kHz en français) est donc lu comme deux coupures, à 1 Hz et 5 Hz. Aucune unité kHz n'est acceptée. | session, code |
| C9 | **À confirmer sur capture** (non mesuré, voir « Reste à faire »). Par carte : réordonner, Contourner, Fiche, plus le badge « SC » sur chaque carte de traitement (`LaneTreatmentCard.qml:148-152`). Par couloir : boutons d'en-tête, destinations et emplacements « + ». `LaneView.qml` contient 21 boutons. | code |
| C10 | **À confirmer sur capture.** | — |
| C11 | **Vérifié.** Aucun état masqué. Une étape contournée est toujours dessinée, avec opacité `bypassedOpacity` (`LaneTreatmentCard.qml:89-90`) sur fond opaque. « Inactif » / « Activer » ailleurs : `controls/Contract.js:129`, `controls/ParameterControl.qml:152`, `controls/StripChainMap.qml:42`, `controls/ToggleSwitch.qml:12`, `controls/ChainStage.qml:138`, `MixerWindow.qml:354`, `panels/GraphInspector.qml:139`, `panels/SignalRoutingMap.qml:320`, `panels/LaneView.qml:947`. | `grep -rn "Inactif\|Activer"` |
| E1 | **Vérifié.** Sur `lanes.changed`, la vue vide toutes les mesures et appelle `refresh()` (`LaneView.qml:466-470`), qui relit tous les couloirs et compare les JSON entiers (l. 41-58). La charge `{laneId, revision}` est ignorée. | code |
| E2 | **Vérifié, et plus large que prévu.** Le rappel de `mutate()` **applique aussi la réponse** (`lanes = lanes.map(...)`, l. 285-289), puis appelle `refresh()` (l. 308). Une commande déclenche donc trois mises à jour : réponse, relecture du rappel et relecture de l'événement. | code |
| E3 | **Vérifié : ce sont des anti-rebonds**, sans répétition. Ils déclenchent toutefois une **relecture** de ressource : `StripChainMap.qml:21-31` (sur changement de réglages ou de connexion), `ProcessingOverview.qml:17-26` (sur visibilité), `ProcessingWorkspace.qml:137-141` (sur `processing` / `variants`). | code |
| E4 | **Vérifié.** `poll: 250` (`timoxvasio-client.js:288`), boucles l. 514-570 et `#waitState` l. 763-772. | code |

## Comparaison des moteurs de graphe

| Critère | QuickQanava | Canevas maison (prolonger `LaneCanvasLinks.qml`) |
|---|---|---|
| Licence | BSD 3 clauses. Licence du sous-module QuickContainers à vérifier. | — |
| Qt 6 | Branche 2.5 ; Qt 6.5 minimum, développée avec Qt 6.6, MSVC 2019 et g++ 11. **Pas qualifiée avec Qt 6.12 et MinGW 13.1**, la chaîne du projet. | Déjà en Qt 6.12 + MinGW. |
| Build Windows | Bibliothèque statique en sous-module CMake : une dépendance de plus dans l'installateur et la CI. | Aucune. |
| Jetons sans style en dur | Délégués QML remplaçables, mais les styles par défaut sont à surcharger tous. | Natif : tout passe déjà par `Theme`. |
| 30 groupes | Conçue pour les graphes libres ; groupes imbriqués pris en charge. | À mesurer : un `Shape` par lien (`CurveRenderer`). Le lot 3 (envois tracés pour la seule sélection) réduit beaucoup le nombre de liens. |
| Acquis à reprendre | Glisser-déposer, emplacements « + », fiche DSP, déplacements confirmés : à recâbler. | Conservés. |

Constat : la topologie est un arbre série/parallèle à disposition calculée, pas un graphe libre édité à la main. La valeur ajoutée de QuickQanava se limite au rendu des groupes et des liens. **Décision à prendre par l'utilisateur.**

## Reste à faire avant le verdict du lot 4

- **Mesure de référence à 30 sources** (temps d'ouverture, images par seconde pendant un déplacement) : non faite. L'application de cette branche compile (`desktop/build-carte`, Qt 6.12 MinGW). Il manque une fixture à 30 sources : `desktop/docs/couloirs/fixture.mjs` n'en crée qu'une.
- **C4 (position de la Somme), C9 et C10** : à confirmer sur une capture de l'application lancée.

## Verdict

| Lot | Verdict | Condition |
|---|---|---|
| 1 · Modèle de présentation | **GO** | Il ne dépend d'aucune décision. Il corrige E1 et E2 en s'appuyant sur `GET /api/lanes/:id`. |
| 2 · Groupes, nœuds, liens | **NO-GO** en attendant les décisions | Moteur de graphe et emplacement de l'état « masqué ». |
| 3 · Échelle de 30 sources | **NO-GO** en attendant | Lot 2 et mesure de référence. |
| 4 · Mesure et nettoyage | **NO-GO** en attendant | Mesure de référence à faire. |
