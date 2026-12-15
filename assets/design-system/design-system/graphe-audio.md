# Graphe audio

Évaluation de la vue **Traitements › Graphe audio** (arbre SuperCollider, cheminement du signal, inspecteur) et proposition de représentation. Sources : l'archive `d90ef42:docs/audits/SCMixer-GUI-navigation-VST3-2026-12-03.zip` (lot 2, commit local `641f619` ; prototype HTML M01–M16 ; captures Qt Q20–Q26 et 01–17 ; code joint), la capture d'écran fournie le 3 décembre et `main@13e064f`. Une sélection de captures est dans le groupe d'assets **Graphe**. La fonctionnalité est en cours d'écriture : l'évaluation porte sur la représentation et sur la frontière avec le moteur, pas sur un code fini.

## Ce que la vue doit permettre

L'archive pose trois questions distinctes, et c'est sa principale qualité :

| Lecture | Question | Source |
|---|---|---|
| Arbre | Quel nœud tourne, dans quel groupe, à quel rang ? | `GET /api/engine/node-tree` (`/g_queryTree`) |
| Carte | Qui écrit sur le bus que lit ce nœud ? | `GET /api/signal-graph` (relu par sclang, dernier écrivain par bus) |
| Fiche UGen | Comment cette définition calcule-t-elle ses sorties ? | `GET /api/synthdefs/{name}/graph` |

Principe affirmé et à garder : **naviguer ne recâble jamais**. Sélectionner, replier, zoomer sont locaux à Qt ; la seule mutation est une action explicite (insérer, éjecter, « Écouter B » de la projection A/B).

## Ce qui empêche de lire le graphe aujourd'hui

1. **Le zoom rétrécit le texte.** `SignalRoutingMap` applique `scale: view.zoom` à toute la feuille (0,6 à 1,8) et la largeur des cartes descend à 88 px. Au zoom 0,6, le `fontSmall` de 12 px devient environ 7 px : c'est l'illisibilité de la capture du 3 décembre (« Entrée, lissage et compressi… » sur des cartes minuscules).
2. **Un badge de bus entre chaque étage.** Les étages d'une source lisent et réécrivent le même bus privé, l'archive le dit. Dessiner une pastille de bus entre chaque paire répète sept fois la même information et coupe la lecture.
3. **Toutes les liaisons convergent au même point.** Les envois des Mix vers les sommes Master et Cue sont des courbes de Bézier qui se rejoignent en éventail ; avec quatre sources on ne sait plus quel trait va où (M02, capture utilisateur).
4. **Les nœuds équivalents ne s'alignent pas.** Faute de clé d'alignement, un nœud absent décale les suivants : l'égaliseur de vlc et celui de mixxx ne sont pas dans la même colonne.
5. **Trois panneaux de poids égal.** L'arbre (lecture technique) prend autant de place que la carte ; la carte occupe le quart haut de sa zone et laisse le reste vide (Q22, capture utilisateur).
6. **Hiérarchie empilée.** « Chaîne de traitements », « Retour », « Graphe audio », « Arbre SuperCollider », « Cheminement du signal », « Inspecteur » : six titres avant le premier nœud.
7. **Contrôles hors style.** « Circuits actifs » est une `CheckBox` Basic (carré noir), les boutons « − » « + » n'indiquent pas le niveau de zoom.
8. **Inspecteur en liste plate.** « Écrit · mixxx · Égaliseur » répété ligne à ligne, sans ordre d'exécution visible ni niveau de signal.

## Adhérence du code (lot 2)

**Ce qui tient.** Les composants du graphe passent déjà par `Theme` (aucune couleur ni taille en dur, sauf `GraphBadge`). La sélection est commune (`navigate(kind, id)`), la mise en page est isolée dans `GraphLayout.js`, l'activité dans `GraphActivity.qml`, le lien Synth ↔ fiches dans `GraphSheets.js`. Le contrat `SignalGraph` est explicite (groupes, *lanes* = bus, nœuds, connexions). Les tests (`tst_graphactivity`, `api-graphs.test.js`) existent.

**Ce qui adhère.**

| Constat | Où | Effet |
|---|---|---|
| Deux chemins `/api/` et le filtrage de `responseReceived` dans la vue | `SignalGraphSnapshot.qml`, `DspGraph.qml` | même défaut que le reste de l'interface |
| Deux relevés (arbre, carte) sans révision commune | `SignalGraphSnapshot.qml` | la vue peut mêler deux états du serveur ; le rapprochement écarte les liens orphelins sans le dire |
| Vocabulaire du moteur dans le rendu : `"master"`, `"cue"`, `stage === "vstReturn"`, `synthDef === "mx_vst3_return_2"` | `GraphLayout.js`, `GraphInspector.qml`, `GraphActivity.qml` | un nouveau type de sortie, une variante de largeur du sélecteur ou un renommage casse la mise en page |
| Colonnes calculées par rang de connexion, sans clé d'alignement publiée | `GraphLayout.js` | nœuds équivalents non alignés d'une rangée à l'autre |
| Zoom géométrique (`scale`) | `SignalRoutingMap.qml` | texte illisible sous 1 (seule l'épaisseur des traits est compensée) |
| 21 couleurs de pastille en dur | `GraphBadge.qml` | repris en tokens `node*` |
| Activité déduite de `sourceMeter` / `outputMeter` seulement | `GraphActivity.qml` | les sections intermédiaires restent « inconnues » ; à afficher comme telles, pas à deviner |

## Principe : le rendu ne sait rien de SCMixer

La structure du graphe est imposée par SuperCollider : des **groupes** qui fixent l'ordre d'exécution, des **nœuds** (Synths) qui lisent et écrivent des **bus**, des bus qui peuvent avoir plusieurs écrivains (somme) ou plusieurs lecteurs. L'interface ne fait que représenter cette structure. Elle ne doit **rien en figer** : ni le nombre de sources ou de sorties, ni la liste des étages, ni leur ordre, ni l'existence de Master et Cue, ni la forme d'un insert, ni les noms de SynthDef.

Le rendu travaille donc sur un **modèle générique**, construit seulement à partir de ce que le moteur relit dans scsynth :

| Concept SuperCollider | Donnée reçue | Représentation |
|---|---|---|
| Groupe | identifiant, parent, enfants dans l'ordre d'exécution, libellé | conteneur ; un groupe de premier niveau qui contient des nœuds = une rangée |
| Nœud (Synth) | identifiant, groupe, rang d'exécution, SynthDef, libellé, bus lus, bus écrits (plage de canaux) | puce posée sur le rail du bus qu'il lit et réécrit |
| Bus | premier canal, largeur, écrivains, lecteurs | **rail** : horizontal tant qu'il ne relie que des nœuds successifs d'un même groupe, **vertical** dès qu'il a plusieurs écrivains (somme) ou relie plusieurs groupes |
| Lecture / écriture | paire (nœud, bus) | liaison orthogonale, un point par connexion |
| Bus privé lu puis relu plus loin | relations de bus | **dérivation** sous le rail (forme d'un insert, d'un départ parallèle ou d'un retour), quel que soit le plug-in ou la SynthDef |
| Sortie matérielle | écriture sur un bus de sortie du serveur | puce terminale en bout de rail |
| Boucle (un nœud lit un bus écrit après lui) | ordre d'exécution + bus | liaison de retour en pointillé, signalée « un cycle de retard » |

**Indices d'affichage facultatifs.** Le moteur peut publier, à côté de la topologie, des indices qui améliorent la lecture : libellé lisible, type de pastille (`kind`), clé d'alignement de colonne (`alignKey` + libellé), point instrumenté. Ce sont des **données**, pas des règles : le rendu les applique quand elles sont là, et reste juste et lisible quand elles manquent ou portent une valeur inconnue (pastille générique, alignement par rang d'exécution, libellé = nom du nœud).

Ce qui est interdit côté Qt : toute liste de types, d'étapes ou de sorties ; toute comparaison avec un identifiant (`"master"`, `"cue"`), un nom de SynthDef (`mx_…`) ou un nom d'étape (`vstReturn`) ; tout nombre de colonnes, de rangées ou de rails fixé à l'avance ; toute dimension hors des tokens.

## Proposition : rails de bus et zoom sémantique (maquette 4)

La maquette `MaquetteGraphe` (groupe *Propositions*) montre **une** topologie, celle du relevé de l'archive. Elle illustre la grammaire visuelle ; elle n'en est pas le modèle. Une session à une source, à vingt sources, à trois sorties ou avec deux inserts doit se dessiner avec les mêmes règles, sans code nouveau.

- **Rails.** Un bus qui traverse une suite de nœuds d'un même groupe est une ligne continue ; les nœuds sont des puces posées dessus. Pas de pastille de bus entre deux nœuds du même rail ; la pastille reste au début du rail pour sélectionner le bus. Libellé du bus = premier canal, largeur (« 274–281 · 8 canaux »).
- **Colonnes.** Si le moteur publie une clé d'alignement, les nœuds de même clé s'alignent d'une rangée à l'autre (aujourd'hui l'étape, ce qui permet de comparer les sources) ; les en-têtes de colonnes sont les libellés publiés. Sans clé, chaque rangée suit son rang d'exécution. Un nœud absent laisse le rail passer.
- **Sommes.** Tout bus à plusieurs écrivains devient un rail vertical, placé après ses écrivains ; chaque écrivain y arrive par un trait orthogonal terminé par un point. Leur nombre n'est pas fixé : deux dans la session de l'archive (Master, Cue), autant qu'il y en a ailleurs. Ce qui lit la somme part du bas de son rail.
- **Dérivations.** Un nœud qui lit le bus du rail et écrit un bus privé, relu plus loin sur le même rail, se dessine sous le rail avec son retour en pointillé. C'est la forme de l'insert VST3 de l'archive, sans que le rendu sache qu'il s'agit d'un VST3.
- **Activité par le trait.** Son détecté : trait plein épais `stateOk` ; silence mesuré : trait plein fin ; non mesuré : pointillé. Les points mesurés viennent de l'indice `instrumented` ; sans lui, tout est « non mesuré ».
- **Zoom sémantique** à trois niveaux (*Groupes · Nœuds · Détail*, libellés à l'écran *Sources · Chaînes · Détail* quand les indices le permettent) au lieu de « − / + » : *Groupes* replie chaque rangée en une ligne de pastilles, une par nœud ; *Nœuds* montre les puces ; *Détail* ajoute SynthDef, numéro de nœud et plages de bus. **Le texte ne descend jamais sous 11 px** ; le défilement remplace la réduction.
- **Disposition calculée, sans position manuelle.** Le placement vient d'un algorithme en couches sur la topologie confirmée (ordre d'exécution, puis flux des bus) ; ses paramètres sont des tokens. **Déplacer un bloc modifie le traitement SuperCollider** (ordre d'exécution, groupe) : c'est une mutation, avec cibles et conséquences fournies par le moteur, aperçu, confirmation, état « Déplacement demandé », puis carte recalculée depuis la nouvelle topologie et annulation par le mouvement inverse.
- **Arbre en tiroir**, toujours synchronisé avec la sélection ; **en-tête unique** (sélecteur `Réglages | Graphe audio`, niveau de détail, *Circuits actifs*, horodatage du relevé, *Actualiser*) ; **inspecteur** construit depuis le modèle (*Écrit par* dans l'ordre d'exécution, *Lu par*, liens vers les réglages et fiches quand le moteur publie la correspondance) ; **colonne étroite** en liste ordonnée par bus.
- **Légende générée** à partir des types et styles présents dans le graphe affiché, pas d'une liste fixe.

## Ce que la proposition demande au contrat

Données d'affichage seulement, sans toucher au traitement du son :

- **La topologie telle que scsynth l'exécute** : groupes et nœuds dans l'ordre d'exécution, et pour chaque nœud ses **bus lus et écrits** avec leur plage de canaux. C'est la donnée de base ; tout le dessin s'en déduit.
- **Une identité stable** par nœud et par groupe (indépendante du numéro scsynth, qui change au redémarrage), pour rétablir sélection et positions.
- **Une révision** commune à l'arbre et au câblage, ou une route qui renvoie les deux d'un coup, avec l'horodatage du relevé.
- **Des indices facultatifs** : libellé, `kind` de pastille, `alignKey` et son libellé, `instrumented`, lien vers les réglages ou la fiche. Le rendu doit fonctionner sans eux.

## Ensembles, types et sélection (maquette 4 ter)

- **Groupes** : cadres emboîtés sans remplissage, étiquette à l'intérieur ; un groupe replié devient une ligne avec une pastille par nœud.
- **Bus** : rail avec sa pastille et sa plage ; couloir translucide (`busLane`) quand il est sélectionné ; un bus créé en cours de session (par exemple pour un insert) se dessine comme les autres, avec son couloir visible en permanence.
- **Types de nœud distincts par la forme** (GraphBadge v2) : entrée et sortie son en cercle (flèche entrante contre haut-parleur), traitement en carré arrondi, sélecteur en losange, plugin en hexagone, bus en gélule, groupe en cadre pointillé. Vérifié en niveaux de gris.
- **Sélection par zones translucides emboîtées**, une par niveau SC (serveur, groupes, élément), plus soutenue à mesure qu'on descend, sous les cadres, rails et nœuds ; fil d'Ariane teinté de la même façon.
- **Inspecteur** : position dans SuperCollider, bus lus et écrits, et une section « Détail du traitement · outils SC » (graphe UGen, contrôles, valeurs courantes via `SynthDescLib`, la SynthDef, `/n_query` ou `Node.trace`), **pas encore implémentée côté moteur** : la vue affiche « Pas encore disponible » sans inventer de données.
