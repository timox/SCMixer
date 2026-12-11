# Graphe audio : corriger le rendu et appliquer la disposition en rails emboîtés

Consigne pour un agent de code qui travaille dans `timox/SCMixer` (Qt 6.12), sur la vue **Traitements › Graphe audio**. Elle part de l'état visible sur la capture du 3 décembre 2026 à 21 h 42 et du code du lot 2 VST3 (`SignalRoutingMap.qml`, `GraphBadge.qml`, `GraphLayout.js`). La cible est la maquette « 4 bis · Graphe audio au niveau Groupes » du design system SCMixer.

## Hors périmètre, sans exception

- **Le traitement du son** : rien dans `engine/sc/`, aucun changement d'ordre d'exécution, de bus ou de routage. Le graphe se contente de représenter ce que relit scsynth.
- **Aucune adhérence au code de SCMixer** : le rendu ne connaît ni `"master"`, ni `"cue"`, ni nom d'étape ou de SynthDef, ni nombre fixe de sources, de sommes ou de colonnes. Il travaille sur des groupes, des nœuds et des bus.
- Le **déplacement des blocs** : il modifie le traitement SuperCollider et relève de `deplacement-blocs-agent.md`. Ici, supprime les positions manuelles du prototype : la carte projette toujours la topologie confirmée.
- Pas de push, une branche `graphe/rendu`, commits en français.

## 1 · Défauts de rendu et leurs causes

| Défaut visible | Cause dans le code | Correction |
|---|---|---|
| **Lignes aliasées** (escaliers, traits fins qui scintillent) | `Shape` avec le moteur par défaut (`GeometryRenderer`) sans antialiasing ; traits de 1,35 px ; feuille entière agrandie par `scale: view.zoom` | `preferredRendererType: Shape.CurveRenderer` sur les `Shape` du graphe (antialiasing analytique, Qt ≥ 6.6) ; épaisseurs 2 et 3 px ; plus de `scale` sur la feuille (le zoom recalcule les coordonnées) ; traits orthogonaux calés sur la grille de pixels (coordonnée entière + 0,5 pour une épaisseur impaire) |
| **Icônes écrasées** | `GraphBadge` dessine un glyphe prévu pour 24 × 24 avec `scale: min(width, height) / 32` (75 % de la taille voulue) ; pastilles de 18 px dans un `RowLayout` qui peut les rendre non carrées ; le `scale` de la feuille s'ajoute | glyphe dans une boîte carrée explicite : `scale: size / 24`, `size` unique pour largeur et hauteur ; dans un layout, `Layout.preferredWidth` = `Layout.preferredHeight` = `Layout.maximumWidth` ; tailles de pastille tirées des tokens (`graphBadgeSize`, `graphBadgeSizeSmall`) ; jamais sous 18 px |
| **Icônes recouvertes par les lignes** | chaque liaison est une `Shape` pleine feuille qui porte **sa propre** pastille de bus ; `z` variable (0 ou 1) selon l'activité ; une liaison déclarée plus tard ou plus active passe sur la pastille d'une autre ; deux liaisons vers le même bus posent leurs pastilles au même endroit | **couches séparées** (voir § 2) : toutes les liaisons sous toutes les pastilles et cartes ; une seule pastille par bus, portée par le rail, pas par chaque liaison ; pastille opaque avec un anneau de 2 px couleur `surfaceDeep` qui détache proprement le trait |
| **Blocs translucides mal placés** | cadres de groupe en `Qt.rgba(…, 0.055)` dessinés **sous** les liaisons, qui les traversent ; position calculée sur des indices de grille (`left`, `top`, `-8`, `-28`), pas sur la géométrie réelle des cartes | cadres **sans remplissage** (contour `line`, titre `fontCaption` `textSecondary` posé dans le contour) ; bornes calculées depuis la géométrie effective de leurs enfants plus une marge en token (`graphFramePadding`) ; recalcul à chaque nouvelle topologie |
| **Faisceaux de courbes** qui convergent et se croisent | `PathCubic` de chaque écrivain vers chaque lecteur, avec une pastille au milieu | liaisons **orthogonales** sur rails (§ 3) ; aucune courbe entre groupes |
| **Une `Shape` par liaison, de la taille de la feuille** | délégué `Shape` `width: sheet.width; height: sheet.height` | une seule `Shape` pour toutes les liaisons (un `ShapePath` par trait, regroupés par style), une seconde pour la sélection |

## 2 · Couches, de bas en haut

| z | Couche | Contenu | Remplissage |
|---|---|---|---|
| 0 | Fond | `surfaceDeep` | opaque |
| 1 | Cadres de groupe | contour seul + titre | **aucun** |
| 2 | Liaisons et rails | une `Shape`, `CurveRenderer` | — |
| 3 | Liaisons sélectionnées | une `Shape`, au-dessus des autres traits | — |
| 4 | Cartes et puces | `surfacePanel`, contour `line` (`accent` si sélectionnée) | **opaque** |
| 5 | Pastilles (bus, types) et points de connexion | opaques, anneau `surfaceDeep` 2 px | **opaque** |
| 6 | Focus clavier, infobulles | `focusRing` 2 px | — |

Aucun élément ne change de couche selon son état (activité, survol) : seul son style change. Aucune transparence sur un élément qui en recouvre un autre.

## 3 · Disposition en rails emboîtés

Tout se déduit du modèle générique (groupes de premier niveau, nœuds, bus lus et écrits), par une fonction pure dans `GraphLayout.js` : entrée = modèle + paramètres (tokens), sortie = géométrie (cartes, rails, segments, points, cadres).

1. **Cartes** : une carte par groupe de premier niveau qui contient des nœuds, empilées dans l'ordre d'exécution, à gauche. Contenu au niveau *Groupes* : pastille de type, libellé, « groupe #id · bus premier–dernier · n can. », une rangée de petites pastilles (une par nœud, état publié), « n nœuds ».
2. **Rails** : un rail vertical par bus qui a **plusieurs écrivains** ou qui relie plusieurs groupes, avec sa pastille de bus (libellé « 264–265 ») en tête. Nombre quelconque.
3. **Envois** : depuis le bord droit de chaque carte, un trait horizontal à la hauteur de la carte, jusqu'au rail le plus éloigné qu'elle alimente ; un **point** (rayon 5) sur chaque rail qu'elle écrit. Un passage sur un rail non écrit reste sans point (et, dans ce cas seulement, le trait s'interrompt sur 6 px de part et d'autre du rail).
4. **Ordre des rails et des lecteurs** (règle des **L emboîtés**, sans aucun croisement) : rails rangés de gauche à droite ; le lecteur du rail *i* est placé sous les cartes, d'autant plus **haut** que le rail est à **droite**. Chaque rail descend jusqu'à son lecteur et tourne à droite vers lui. Aucun retour ne coupe un autre rail.
5. **Lecteurs** : cartes à droite, dans leur cadre de groupe si elles partagent un groupe ; sous-titre « lit 264–265 · écrit 268–269 » ; une puce terminale « sortie » quand le bus écrit est une sortie du serveur.
6. **Sélection** : le bus sélectionné, ses envois et son retour passent en `accent` 3 px (couche 3) ; carte lectrice en contour `accent`. Le reste ne bouge pas.
7. **Espace** : la carte occupe la hauteur utile ; les paramètres d'espacement (rangée, écart entre rails, marge) viennent des tokens `graphRowGap`, `graphRailGap`, `graphFramePadding`, `graphNodeWidth`, `graphNodeHeight`. Aucune constante dans le QML.

Aux niveaux *Nœuds* et *Détail*, la même règle s'applique à l'intérieur des groupes (rail horizontal pour un bus traversé par des nœuds successifs, dérivation pour un bus privé relu plus loin), comme décrit à l'étape G de `refonte-graphique-agent.md`.

## 4 · En-tête et inspecteur (rappel de la maquette)

- Une seule ligne : `Réglages | Graphe audio` (remplace « Retour »), `Groupes · Nœuds · Détail` (remplace « Vue d'ensemble », « − », « + »), `Toggle` « Circuits actifs » (remplace la case noire), « Relevé hh:mm:ss · n groupes · n sommes », Actualiser. Plus de titres « Arbre SuperCollider » ni « Cheminement du signal ».
- Arbre en tiroir de 34 px à gauche, synchronisé.
- Inspecteur d'un bus : « Bus 264–265 », « stéréo · 4 écrivains · 1 lecteur », *Écrit par · ordre d'exécution* (liste numérotée), *Lu par*, *Aller à*. Inspecteur de la session : liste des groupes avec leur nombre de nœuds, au lieu d'une liste vide très espacée.

## 5 · Tests

- **Rendu** : capture à 1280 × 800 et à 1920 × 1080 ; agrandissement ×4 d'une diagonale et d'un trait horizontal : bords antialiasés, pas d'escalier.
- **Couches** : sur chaque capture, aucune pastille ni carte traversée par un trait (test QML : pour chaque pastille, `z` > `z` de la couche des liaisons, et son rectangle ne contient aucun pixel de trait après rendu).
- **Icônes** : chaque `GraphBadge` a `width === height` et un glyphe à l'échelle `size / 24`.
- **Cadres** : aucun cadre rempli ; chaque cadre contient entièrement ses cartes, y compris après un changement de topologie.
- **Croisements** : sur les fixtures (1, 4 et 20 groupes ; 1, 2 et 3 sommes ; une somme sans lecteur ; un groupe qui n'écrit qu'une somme), aucun segment de retour ne coupe un rail ; aucun point de connexion sur un rail non écrit.
- **Généricité** : recherche dans `Graph*` / `Signal*` sans `"master"`, `"cue"`, nom d'étape, nom de SynthDef ni dimension en dur ; mêmes rendus corrects sans indices d'affichage.
- **Zéro mutation** pour sélection, repli, niveau de détail, zoom.

## Sortie

Captures avant / après à la même taille que la capture de 21 h 42, tests au vert, note dans `desktop/docs/restructuration.md` (section graphe audio) listant les défauts corrigés.
