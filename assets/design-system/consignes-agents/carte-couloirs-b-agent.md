# Consigne agent · Une carte par couloir (proposition B)

Décision de l'utilisateur du 12 décembre 2026, après l'essai de la carte commune livrée sur `couloirs-carte/lots-1-a-3` (retour d'essai : `d90ef42:docs/design/couloirs-carte-2026-12-12/retour-essai/NOTE.md`). L'utilisateur a retenu la **proposition B** : une carte par couloir, en pleine largeur, et on passe d'un couloir à l'autre par un sélecteur ou en suivant les envois.

**Définitions qui font foi** : `design-system/couloirs.md`, **§ 10** (nouveau). Il remplace les § 9.1 (groupes sur une carte commune), 9.4 (échelle, zoom sémantique) et 9.5 (barre). Restent valables : § 9.2 (nœuds), § 9.2 bis (actif / contourné et affiché / masqué), § 9.3 (liens), et les § 1, 2, 5, 7, 8.

**Maquettes** (planche commentée : `docs/design/couloirs-carte-2026-12-12/proposition-b/`) :

| Maquette | Ce qu'elle montre |
|---|---|
| `CarteCouloirSignal` | Carte d'un couloir de source : sélecteur, étapes fixes contournées cachées, blocs placés librement, envois cliquables et leur menu |
| `CarteCouloirBus` | Carte d'un bus : arrivées nommées en colonne, sélecteur ouvert |
| `CarteMenusContextuels` | Les menus au clic droit, objet par objet |
| `CarteCouloirNeuf` | Couloir neuf presque vide, menu « Insérer ici » |
| `CouloirsListe` | La présentation Liste en tableau |

Rendus : `design-system/rendus/`. Les annotations numérotées ne font pas partie de l'interface.

Cette consigne **succède** à `carte-couloirs-agent.md` pour l'organisation de la vue. Elle reprend le code de `couloirs-carte/lots-1-a-3` (modèle, événements, deux états, format des valeurs) au lieu de repartir de zéro.

## Règles qui ne se discutent pas

1. **Pas de style en dur.** Couleurs, tailles, rayons, polices, ombres viennent de `Theme` (jetons `desktop/design/tokens.json`, thème `cible`). Un jeton manquant s'ajoute aux jetons et se signale ; on ne l'invente pas dans un QML.
2. **Graphisme actuel conservé** : cartes de traitement, gélules, poignées, boutons bordés, volets latéraux. Ce chantier change l'organisation, pas l'apparence des blocs.
3. **Piloté par les événements** (`pilotage-evenements-agent.md`) : la carte se met à jour sur `lanes.changed`, couloir par couloir. La réponse d'une commande sert au refus et à l'annulation, pas à l'affichage. Ce qui est en place sur la branche d'essai est gardé.
4. **Deux états distincts** (§ 9.2 bis, `AGENTS.md`) : `bypass` (moteur) et masquage (vue). Cacher une étape n'envoie **aucune** commande au moteur. Une étape active est toujours affichée.
5. **Chaque réglage affiché donne accès à sa fiche DSP**, désormais par le menu contextuel (« Fiche DSP ») et le bouton « Fiche » de la carte.
6. **Le routage appartient à TimoxVasio** : les entrées d'un couloir sont lues, jamais éditées ici.
7. Pas de push sur `main`, pas de merge. Commits en français à l'impératif. Vérifications avant commit selon `AGENTS.md`.

## Étape 0 · Vérification (obligatoire, avant toute modification)

Pars de `couloirs-carte/lots-1-a-3`. Vérifie chaque point dans le code et dans l'application lancée ; écris le résultat dans `docs/design/couloirs-carte-2026-12-12/proposition-b/rapport-lot-0.md` sous forme de tableau **point · vérifié / infirmé · preuve (fichier:ligne, capture)**.

| # | Point à vérifier | Où regarder |
|---|---|---|
| P1 | La disposition dépend du zoom : `layoutMap` reçoit `viewWidth = pan.width / zoom` et `maxColumns`, donc dézoomer élargit les colonnes au lieu de montrer plus (capture 09). | `LaneMapCanvas.qml` l. 32–33, `LaneMap.js` `layoutMap` |
| P2 | Deux paliers automatiques : `compact` sous `Theme.laneMapZoomHeaders` (0,7) et `folded` sous `Theme.laneMapZoomCollapsed` (0,5). | `LaneMapCanvas.qml` l. 19–20, `Theme.qml` l. 248–250 |
| P3 | Tous les couloirs partagent une seule carte (groupes en colonnes, sources à gauche, bus et sorties à droite), avec la mini-chaîne de chaque groupe replié. | `LaneMap.js` `describe`, `layoutMap`, `miniChain` |
| P4 | Le placement libre n'existe que dans la présentation Liste (`LaneCanvas/placements`), pas sur la carte. | `LaneView.qml` l. 330–348 |
| P5 | Seule la gélule contournée a un menu (`LaneMapPill.qml`) ; le clic droit sur une carte de traitement ouvre la fiche sans menu ; aucun menu sur un groupe, une bande, un lien, une sortie ou le fond. | `LaneMapPill.qml` l. 23–60, `LaneTreatmentCard.qml` l. 257 |
| P6 | Le masquage est un ensemble local d'étapes (`LaneMap/hidden`) ; il n'existe pas de règle « cacher les étapes fixes contournées » par défaut. | `LaneView.qml` l. 196–290, `LaneMap.js` `isHidden` |
| P7 | Comment distinguer une **étape fixe** d'une étape ajoutée par l'utilisateur, et connaître la **place fixe** d'une étape dans la chaîne. Piste : `custom`, `settings.inserted`, `moveTargets`, et les offres d'insertion (`offer.after`). | `engine/src/session/lane-steps.js` l. 31 et 113, `session-lanes.js` l. 21 et 124, `LaneView.qml` `acceptsConnection` |
| P8 | Le survol d'un groupe remplace les envois de la sélection (capture 02). | `LaneMapCanvas.qml` `sendLinks`, `LaneMap.js` l. 463 |
| P9 | Une étape ajoutée dans une bande ou un bus s'affiche « Traitement » au lieu de son type (capture 03). | `LaneView.qml` `shortLabel`, `LanePresentation.js` |
| P10 | La présentation Liste est faite de rangées de cartes complètes (capture 13), pas d'un tableau. | `LaneView.qml` (branche `mapMode === false`), `LaneRow.qml` |
| P11 | Existe-t-il une lecture des couloirs reçus par un bus ou une sortie (arrivées) sans parcourir tous les couloirs ? | `ProcessingResources`, `GET /api/lanes` |

Termine par un verdict **GO / NO-GO** pour chaque lot.

## Lot 1 · Modèle : une carte par couloir

Dans `LaneMap.js` (testé par `desktop/tests/lane-map.test.mjs`) :

- **Description d'une carte** pour un couloir donné : source ou arrivées (renvois), étapes affichées, sous-groupes de bande, envois (renvois), compteur d'étapes cachées et leur emplacement sur chaque lien (pour la pastille ambre).
- **Disposition indépendante du zoom et de la fenêtre** (corrige P1) : position par défaut de gauche à droite, puis **positions enregistrées par couloir et par étape** dans les réglages locaux (`LaneMap/placements`, clé `couloir/étape`). « Ranger automatiquement » efface les positions du couloir.
- **Règle d'affichage par défaut** : étape fixe **et** contournée ⇒ cachée, tant que l'option « Cacher les étapes contournées » est cochée (réglage local, coché par défaut). Les masquages individuels existants (`LaneMap/hidden`) restent. Une étape active n'est jamais cachée.
- **Carte d'enchaînement** : une liste ordonnée de couloirs, un cadre par couloir, positions des cadres enregistrées. Les enchaînements s'enregistrent dans les réglages locaux, comme le masquage (même choix que le rapport du lot 0).
- Tests : couloir neuf (Entrée, étapes actives par défaut, Mix ; les autres cachées), Kick de l'essai (4 actives, 6 cachées, pastilles 2 et 4), bus (arrivées en colonne), répartiteur à 3 bandes, une position enregistrée qui survit à un `lanes.changed`, une étape qui redevient active et réapparaît, disposition identique à 50 % et à 100 %.

## Lot 2 · Carte d'un couloir et navigation

- **Carte pleine largeur** : plus de groupes en colonnes ni de mini-chaînes sur la carte. Surface sans limite (barres de défilement, glisser du fond). Retire la mini-carte et « Tout replier ».
- **En-tête de carte** : nom, méta (« source · Entrées 1 · 4 actives »), M / S, compteur « *n* contournées masquées · Afficher », « Cartes : Complètes / Compactes », zoom « − · valeur · + · Ajuster ».
- **Zoom optique seul** (corrige P2) : supprime `compact` et `folded` liés au zoom et les jetons `laneMapZoomHeaders` / `laneMapZoomCollapsed`. Le mode compact ne vient que du choix « Compactes ».
- **Sélecteur de couloir** dans la barre de la vue, ◂ ▸, liste déroulante Sources / Bus / Sorties avec recherche, « Masquer de cette liste… », « Gérer les enchaînements… ».
- **Renvois** : chaque envoi est un nœud nommé cliquable vers la carte de sa destination ; sur un bus ou une sortie, les arrivées sont des renvois en colonne. Sous-titre « reçoit *n* ».
- **Sélection et survol** (corrige P8) : la sélection garde son lien ; le survol en éclaire un de plus, sans l'effacer.
- **Déplacement des blocs** à la souris sur la carte, avec les positions du lot 1.

## Lot 3 · Menus contextuels et insertion

- Menus du § 10.6 sur chaque objet : étape active, étape contournée affichée, lien, couloir (en-tête de carte, entrée du sélecteur, ligne de liste), envoi ou renvoi, fond de carte. Action courante en tête ; action impossible grisée avec sa raison. Réutilise `Styled.Menu` comme `LaneMapPill.qml`.
- Le clic droit sur une carte de traitement ouvre le **menu** ; « Fiche DSP » y figure (et le bouton « Fiche » reste).
- **« + » au survol d'un lien** et « Insérer ici » (§ 10.5) : étapes fixes à leur place (« Afficher (reste contourné) », « Afficher et réactiver »), les autres grisées avec leur place, puis la bibliothèque. Réutilise les offres d'insertion existantes (`moveTargets`, `offer.after`) : n'invente pas de positions côté vue.
- « Masquer toutes les contournées de ce couloir », « Cacher les étapes contournées » (fond), astuce « Clic droit : actions » une fois par session.
- Corrige P9 : une étape ajoutée porte le nom de son type.

## Lot 4 · Enchaînements, Masquer de la liste, Liste en tableau

- « Ouvrir l'enchaînement jusqu'à … » depuis un envoi (suit les envois jusqu'à une sortie), « Ajouter à un enchaînement ▸ », « Gérer les enchaînements… » (renommer, supprimer). Carte d'enchaînement : un cadre par couloir, « Ouvrir la carte ↗ » dans chaque cadre.
- « Masquer de la liste » : retire un couloir du sélecteur et des propositions d'enchaînement (réglage local), sans effet sur le son.
- **Liste en tableau** (corrige P10, § 10.7) : une ligne par couloir, colonnes Couloir, Type, Entrées, Étapes, Destinations, M / S, Dans la liste. Double-clic : ouvrir la carte. Le réordonnancement et l'insertion par glisser passent sur la carte (lot 3) ; retire les rangées de cartes de la Liste une fois cela fait.

## Lot 5 · Mesure et nettoyage

Mesure avec 30 sources réelles et SuperCollider démarré : ouverture d'une carte, changement de couloir, déplacement d'un bloc, zoom. Retire le code devenu mort (colonnes, mini-chaîne de carte, paliers, filtres de la barre), en le prouvant par une recherche. Captures avant / après comparées aux maquettes.

## ⚙ Points qui demandent une décision (à signaler, pas à trancher)

- **Vrai couloir vide dans le moteur** (Entrée → Mix sans étapes fixes) : étendre `inserted` aux autres étapes fixes touche les presets, les sessions, le redémarrage et l'échec d'insertion. Décision audio de l'utilisateur ; hors de ce chantier.
- **Égaliseur actif par défaut** sur une source neuve : c'est ce que montrent les captures. Le passer contourné par défaut est un choix audio à soumettre.
- **Saisie des coupures** du répartiteur (« 1,5 » compte deux coupures) et limite basse : déjà signalées au rapport des lots 1 à 3, toujours ouvertes.
- Si P7 montre que la vue ne peut pas connaître la place fixe d'une étape sans route moteur : décris la route nécessaire et attends l'accord.

## Rapport attendu

Un fichier par lot dans `docs/design/couloirs-carte-2026-12-12/proposition-b/` (`rapport-lot-0.md`, `rapport-lot-1.md`…) : tableau de l'étape 0, fichiers changés, captures, tests passés, réserves. Les points ⚙ en tête du rapport du lot 0.
