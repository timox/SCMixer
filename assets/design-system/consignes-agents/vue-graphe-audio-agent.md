# Vue Traitements › Graphe audio · instructions de mise en œuvre

Consigne autonome pour un agent de code qui travaille dans `timox/SCMixer` (Qt 6.12) **sur cette vue uniquement**. Les lots de restructuration sont faits : thème en rôles généré depuis `desktop/design/tokens.json`, couche de ressources, `SignalTopology` (topologie exécutée, identités stables, révision, indices facultatifs), `detailLevel`, tokens `node*`. Cette consigne remplace, pour cette vue, `rendu-graphe-audio-agent.md` et l'étape G de `refonte-graphique-agent.md`.

Références visuelles, fournies à côté de cette consigne (PNG pour voir, HTML autonome à ouvrir dans un navigateur, tokens Ardoise intégrés) :

| Fichier | Contenu |
|---|---|
| `maquette-4bis-graphe-niveau-groupes.png` / `.html` | niveau *Groupes*, rails emboîtés, aucun croisement |
| `maquette-4ter-graphe-niveau-noeuds.png` / `.html` | niveau *Nœuds*, groupes et bus en ensembles, sélection par zones translucides, inspecteur |
| `graphbadge-v2-planche.png` / `.html` | jeu de pastilles, en couleur et en niveaux de gris |

Les mêmes maquettes sont dans le design system SCMixer (groupe *Propositions*). Elles montrent une topologie parmi d'autres : reprends leurs règles, pas leurs nombres ni leurs noms. Point de départ : les captures du 3 décembre 2026 (21 h 42) et le code du lot 2 VST3.

## Ce que tu ne fais pas

- **Aucune modification du traitement du son** : rien dans `engine/sc/`, aucun changement de bus, d'ordre d'exécution ou de routage depuis ta propre initiative.
- **Aucune adhérence au code de SCMixer.** La structure est imposée par SuperCollider (serveur, groupes, nœuds, bus). Le QML et le JavaScript de la vue ne contiennent aucun nom d'étape, de sortie (`"master"`, `"cue"`), de SynthDef (`mx_…`), aucune liste de types figée, aucun nombre fixe de groupes, de nœuds, de bus, de colonnes ou de rails, aucune dimension en dur.
- Pas de push. Branche `vue/graphe-audio`, commits en français à l'impératif.

## 1 · Modèle affiché

Tout vient de `SignalTopology` :

| Élément SC | Donnée | Notes |
|---|---|---|
| Serveur | racine de l'arbre | niveau 0 de la sélection |
| Groupe | identité stable, parent, enfants ordonnés, libellé | imbrication quelconque |
| Nœud | identité stable, groupe, rang, SynthDef, bus lus et écrits (premier canal, largeur), libellé | |
| Bus | premier canal, largeur, écrivains, lecteurs | **un bus peut apparaître à tout moment** (par exemple créé pour un insert) : il se dessine comme les autres |
| Indices facultatifs | `kind`, `alignKey` / `alignLabel`, `instrumented`, `settingsLink`, `sheets` | le rendu reste juste sans eux |

**Type d'un nœud** (`hints.kind`), avec repli générique si absent ou inconnu :

| Type | Rôle dans SC | Pastille |
|---|---|---|
| `input` · entrée | nœud qui lit une entrée du serveur | **cercle**, flèche qui entre dans une barre, couleurs `nodeSource*` |
| `synth` · traitement | nœud qui lit et réécrit un bus | **carré arrondi**, onde, `nodeSynth*` (repli par défaut) |
| `selector` · sélecteur | nœud qui choisit entre deux bus (interrupteur direct / effet) | **losange**, aiguillage deux entrées → une sortie, `nodeMerge*` |
| `vst` · plugin | nœud hébergeant un plugin | **hexagone**, prise, `nodeVst*` |
| `output` · sortie son | nœud qui écrit une sortie du serveur | **cercle**, haut-parleur, `nodeOutput*` |
| bus | — | **gélule**, deux traits, `nodeBus*` |
| groupe | — | **cadre en pointillé**, coins, `nodeGroup*` |

Entrée et sortie partagent le cercle : elles se distinguent par le glyphe (flèche entrante contre haut-parleur) et par leur position (début contre fin de rail). Les cinq autres formes sont toutes différentes.

## 2 · Pastilles (`GraphBadge`)

- Table `kind` → { forme, glyphe, famille de tokens } déclarée **en données** (un fichier JSON ou un objet unique), jamais en branches de code. Ajouter un type = ajouter une entrée et trois tokens.
- Formes et glyphes en `Shape` avec `preferredRendererType: Shape.CurveRenderer` ; glyphe dessiné dans une boîte de 24 unités, mis à l'échelle `size / 24` ; pastille toujours carrée (`width === height`), même dans un layout.
- Tailles : 28 px (inspecteur), 16 px (nœud), 12 à 14 px (groupe, bus, légende). Jamais en dessous de 12 px.
- **Vérification obligatoire** : capture de la planche des pastilles en couleur **et en niveaux de gris** à 28, 20 et 16 px ; chaque type doit se reconnaître sans la couleur.

## 3 · Ensembles : groupes et bus

**Groupes.** Chaque groupe est un **cadre emboîté** : contour 1 px `line`, rayon `radiusLg` (le groupe de premier niveau du serveur en pointillé), **aucun remplissage hors sélection**, étiquette à l'intérieur en haut à gauche (pastille groupe 12 px + « Groupe #id · libellé » en `fontCaption` `textSecondary`). Marge intérieure `graphFramePadding`. Un groupe replié devient une ligne : `▸`, étiquette, pastille du bus, une petite pastille par nœud (état publié), « n nœuds, replié ». Un groupe vide reste visible avec « vide ».

**Bus.** Chaque bus est identifiable comme un ensemble :
- **rail horizontal** quand il traverse des nœuds successifs d'un même groupe, avec sa pastille et son libellé (« 274–281 · 8 can. ») à côté de l'étiquette du groupe ;
- **couloir** (`busLane`, translucide, sous les rails) le long du rail quand le bus est sélectionné ou survolé ;
- **rail vertical** pour un bus à plusieurs écrivains ou reliant plusieurs groupes, pastille et libellé en tête, envois orthogonaux avec un point par connexion ;
- **bus privé relu plus loin** (cas de l'insert) : **dérivation** sous le rail, couloir du bus créé visible en permanence, pastille du bus avec sa plage, mention « bus créé » si le moteur la publie ; retour en pointillé `nodeBusLine` vers le sélecteur ;
- lecteurs des rails verticaux placés en **L emboîtés** : plus un rail est à droite, plus son lecteur est haut ; aucun retour ne coupe un rail.

## 4 · Sélection : des zones translucides qui disent où l'on est dans SC

La sélection montre **tous les niveaux** qui contiennent l'élément choisi, du serveur jusqu'à lui, par des **zones translucides emboîtées**, plus soutenues à chaque niveau :

| Niveau | Token | Valeur proposée |
|---|---|---|
| groupe du serveur | `selectionZone1` | `rgba(153,195,203,.05)` |
| groupe intermédiaire | `selectionZone2` | `rgba(153,195,203,.08)` |
| groupe qui contient l'élément | `selectionZone3` | `rgba(153,195,203,.13)` + contour 1,5 px `accent` |
| élément sélectionné (nœud) | `selectionZone4` | `rgba(153,195,203,.24)` + contour 1,5 px `accent` |
| bus sélectionné | `busLane` | `rgba(246,221,166,.10)` le long de tout son trajet, rails en `accent` 3 px |

Au-delà de quatre niveaux d'imbrication, les niveaux supérieurs restent à `selectionZone1`. Les valeurs sont dans `tokens.json`, pas dans le QML.

- Les zones se dessinent **sous** les cadres, les rails et les nœuds : elles teintent le fond, elles ne recouvrent rien.
- **Fil d'Ariane** sous l'en-tête : « Serveur SC › Groupe #1 › Groupe #1006 › Groupe #1049 · mixxx › Nœud #1052 · Égaliseur », chaque segment teinté avec la même zone que sur la carte ; cliquer un segment sélectionne ce niveau.
- Sélectionner un groupe : zones jusqu'à ce groupe. Sélectionner un bus : couloir et rails en `accent`, écrivains et lecteurs entourés d'un contour `accent`.
- La sélection survit à un redémarrage du moteur (identité stable). Elle n'envoie **aucune** requête.

## 5 · Couches, de bas en haut

| z | Contenu | Remplissage |
|---|---|---|
| 0 | fond de la carte `surfaceDeep` | opaque |
| 1 | zones de sélection, couloirs de bus | **translucide**, sous tout le reste |
| 2 | cadres de groupe | contour seul |
| 3 | rails et liaisons (une seule `Shape`, `CurveRenderer`) | — |
| 4 | rails et liaisons sélectionnés | — |
| 5 | nœuds | opaques (`surfacePanel`) |
| 6 | pastilles, points de connexion (anneau 2 px `surfaceDeep`) | opaques |
| 7 | focus clavier, indicateurs de geste, infobulles | — |

Aucun élément ne change de couche selon son état. Traits de 2 et 3 px, antialiasés ; traits orthogonaux calés sur la grille de pixels. Plus de `scale` sur la feuille : le zoom recalcule les coordonnées.

## 6 · Niveaux de détail

| Niveau | Contenu |
|---|---|
| *Groupes* | une carte par groupe de premier niveau, une pastille par nœud, rails verticaux des bus partagés (maquette 4 bis) |
| *Nœuds* | cadres emboîtés, nœuds avec pastille et libellé court (élidé, infobulle), rails, dérivations (maquette 4 ter) |
| *Détail* | en plus : SynthDef, numéro de nœud, plages de bus lues et écrites, en `fontMono` 11 |

Les groupes peuvent être repliés individuellement à tout niveau. **Aucun texte sous 11 px**, à aucun niveau ; si la carte déborde, elle défile.

## 7 · Inspecteur (280 px)

Construit depuis le modèle, selon l'élément sélectionné :

- **En-tête** : pastille 28 px, libellé `fontTitle`, « nœud #id · SynthDef · type » en `fontCaption`.
- **Position dans SuperCollider** : chemin de groupes et rang (« rang 2 sur 7 dans son groupe »), dans un encadré teinté `selectionZone3`.
- **Bus** : lus et écrits, en `fontMono`. Pour un bus : *Écrit par · ordre d'exécution* (liste numérotée), *Lu par*. Pour un groupe : enfants dans l'ordre, nombre de nœuds.
- **Détail du traitement · outils SC** (nœud uniquement) : onglets *Graphe UGen*, *Contrôles*, *Valeurs*. **Pas encore implémenté côté moteur** : affiche l'état « Pas encore disponible » avec la liste des sources prévues, sans données inventées. Contrat à attendre du moteur (à valider par l'utilisateur) :
  - *Contrôles* : noms, valeurs par défaut, plages, depuis `SynthDescLib` / `SynthDesc` ;
  - *Graphe UGen* : UGens, entrées et sorties, depuis la SynthDef (équivalent de `SynthDef.dumpUGens`, ou la route `GET /api/synthdefs/{name}/graph` déjà prévue) ;
  - *Valeurs* : valeurs courantes du nœud, depuis `/n_query` ou `Node.trace` (`/n_trace`).
  Prévois les trois états : *indisponible* (route absente), *chargement*, *erreur avec raison* ; le rendu du graphe UGen réutilise `GraphBadge` et les mêmes règles de couches.
- **Aller à** : uniquement les liens publiés (`settingsLink`, `sheets`, position dans l'arbre).
- Liens orphelins de la topologie : « Liaisons non rapprochées » en `stateWarn`.

## 8 · En-tête, tiroir, légende, états

- En-tête sur une ligne : `Réglages | Graphe audio`, `Groupes · Nœuds · Détail`, `Toggle` « Circuits actifs », « Relevé hh:mm:ss · n groupes · n bus », Actualiser. Supprime « Retour », « Vue d'ensemble », « − », « + », la case noire et les titres « Arbre SuperCollider » / « Cheminement du signal ».
- Arbre SC en tiroir de 34 px à gauche, synchronisé avec la sélection (même fil d'Ariane, mêmes zones).
- **Légende générée** à partir des types, styles et zones présents à l'écran.
- Activité (si « Circuits actifs ») : son détecté = trait 3 px `stateOk`, silence mesuré = 2 px `controlBorder`, non mesuré = pointillé. Points mesurés lus dans `instrumented`.
- États de la vue : moteur arrêté, déconnecté, relevé ancien (`status`) dits en toutes lettres à la place de l'horodatage ; la carte reste affichée en grisé avec l'heure du dernier relevé.
- Colonne étroite (355 px) : liste ordonnée par bus avec le fil d'Ariane en tête ; inspecteur sous la liste.

## 9 · Déplacement des blocs

Déplacer un bloc **modifie le traitement SuperCollider**. Ce geste suit `deplacement-blocs-agent.md` et reste **désactivé par un drapeau** tant que le côté moteur n'est pas spécifié. Dans cette vue : aucune position manuelle, pas de « Réorganiser », la carte projette toujours la topologie confirmée ; la couche 7 est réservée aux indicateurs du geste.

## 10 · Tokens à ajouter

Dans `desktop/design/tokens.json`, puis `node desktop/tools/gen-theme.mjs` : `selectionZone1` à `selectionZone4`, `busLane`, `graphNodeWidth` (66), `graphNodeHeight` (34), `graphRowGap`, `graphRailGap` (60), `graphFramePadding` (12), `graphBadgeSize` (16), `graphBadgeSizeSmall` (12), `graphBadgeSizeLarge` (28). Valeurs entre parenthèses : celles de la maquette, à ajuster.

## 11 · Tests

Fixtures de topologie en JSON, sans scsynth :

- **Variété** : 1, 4 et 20 groupes ; groupes imbriqués sur 5 niveaux ; 1, 2 et 3 bus partagés ; un insert qui **crée un bus** en cours de session (nouvelle révision) ; deux inserts sur un groupe ; un sélecteur ; un cycle ; un groupe vide ; un bus sans lecteur.
- **Sans indices** et **indices inconnus** : rendu juste, pastille générique.
- **Pastilles** : planche en couleur et en niveaux de gris ; carrées ; échelle `size / 24`.
- **Zones** : pour une sélection à chaque niveau (serveur, groupe, nœud, bus), les zones attendues sont présentes, sous les nœuds et les rails ; le fil d'Ariane correspond.
- **Couches** : aucune pastille ni nœud traversé par un trait ; aucun cadre rempli hors sélection.
- **Croisements** : aucun retour de rail vertical ne coupe un autre rail.
- **Texte** : rien sous 11 px à aucun niveau de détail.
- **Inspecteur** : états *indisponible*, *chargement*, *erreur* de la section « outils SC » ; aucune donnée inventée.
- **Zéro mutation** : sélection, repli, niveau de détail, défilement, zoom.
- **Généricité** : recherche dans `desktop/qml/panels/Graph*` et `Signal*` sans `"master"`, `"cue"`, `mx_`, nom d'étape, type codé en branche, chemin `/api/` ni dimension en dur.

## Sortie

Captures à 1280 × 800, 1920 × 1080 et 355 px, comparées aux maquettes 4 bis et 4 ter ; planche des pastilles en couleur et en niveaux de gris ; tests au vert ; note dans `desktop/docs/restructuration.md` (section graphe audio).

## Décisions à demander à l'utilisateur

- Arbre SC ouvert ou fermé par défaut.
- Valeurs des zones translucides après essai sur écran réel.
- Contrat des trois onglets « outils SC » de l'inspecteur (côté moteur).
- Déplacement des blocs : voir `deplacement-blocs-agent.md`.
