# Complément à la restructuration : graphe audio (lot 7)

Consigne pour l'agent de code qui exécute `restructuration-gui-agent.md`. **Elle ne modifie pas les lots 0 à 6 en cours** : ce lot s'ajoute à la suite. Commence-le seulement quand les lots 1 et 2 sont relus et fusionnés, et quand le code du graphe audio (lot 2 VST3) est sur la branche de travail.

Sources : `main@57c4af2`, archive `d90ef42:docs/audits/SCMixer-GUI-navigation-VST3-2026-12-03.zip` (commit local `641f619`, code dans `code-lot2/` et `premier-dossier/sources/` ; captures `graphe-disposition.png` et `graphe-deplacement.png` : prototype de déplacement, à remplacer par `deplacement-blocs-agent.md`). Les règles, interdits et commandes de `restructuration-gui-agent.md` s'appliquent sans changement : **aucune modification du traitement du son**, pas de push, une branche par lot, rendu identique.

## Principe directeur : aucune adhérence, rien de figé

La logique du graphe (groupes, ordre d'exécution, nœuds, bus, sommes) est **imposée par SuperCollider**. L'interface la représente ; elle ne la reproduit pas et n'en suppose rien. À la fin du lot :

- le rendu travaille sur un **modèle générique** (groupes, nœuds, bus lus et écrits) construit seulement depuis la topologie relue dans scsynth ;
- **aucune connaissance de SCMixer** dans le QML et le JavaScript du graphe : pas de liste d'étapes, de types de nœud ou de sorties ; pas de comparaison avec un identifiant (`"master"`, `"cue"`), un nom d'étape (`vstReturn`) ou un nom de SynthDef (`mx_…`) ;
- **rien de figé** : nombre de groupes, de nœuds, de colonnes, de rangées, de sommes et de dérivations quelconque ; dimensions et écarts lus dans les tokens ; types de pastille extensibles par les tokens ;
- les **indices d'affichage** publiés par le moteur (`kind`, `alignKey`, `instrumented`, libellés, liens) sont des données facultatives : le rendu les applique s'ils sont là et reste juste sans eux.

## État de départ

| Constat | Où |
|---|---|
| Chemins `/api/engine/node-tree` et `/api/signal-graph` dans la vue, filtrage de `responseReceived` | `SignalGraphSnapshot.qml` |
| Chemin `/api/synthdefs/{name}/graph` dans la vue | `DspGraph.qml` |
| Deux relevés lus séparément, sans révision commune ; liens orphelins écartés sans signalement | `SignalGraphSnapshot.qml`, `GraphLayout.js` |
| Noms du moteur dans le rendu : `"master"`, `"cue"`, `stage === "vstReturn"`, `synthDef === "mx_vst3_return_2"` | `GraphLayout.js`, `GraphInspector.qml`, `GraphActivity.qml` |
| Placement qui dépend de ces noms (colonne des sorties, rangée du retour VST3) | `GraphLayout.js` (`project`) |
| Zoom géométrique : `scale: view.zoom` sur toute la feuille, texte réduit avec | `SignalRoutingMap.qml` |
| Dimensions en dur (cartes 88–200 × 50, écart 48, rangée 100) | `SignalRoutingMap.qml` |
| 21 couleurs et 7 glyphes de pastille dans une table fixe | `GraphBadge.qml` |
| Points mesurés codés en dur (entrée des sources, `["master","cue"]`) | `GraphActivity.qml` |

## Étapes

1. **Contrat de topologie** (côté `engine/src/contract` et `engine/src/runtime`, données d'affichage seulement) :
   - **topologie exécutée** : groupes (identité, parent, enfants dans l'ordre d'exécution, libellé) et nœuds (identité, groupe, rang, SynthDef, libellé, **bus lus et bus écrits** avec premier canal et largeur, marque « sortie matérielle » quand le bus écrit est une sortie du serveur) ;
   - **identité stable** par groupe et par nœud, indépendante du numéro scsynth ;
   - **révision** et **horodatage** communs : une route `GET /api/signal-topology` qui renvoie arbre et câblage dans la même réponse, ou les deux routes existantes avec la même révision ;
   - **indices facultatifs**, regroupés dans un objet `hints` par nœud ou par groupe : `label`, `kind` (type de pastille), `alignKey` et `alignLabel` (aujourd'hui l'étape et son libellé), `instrumented`, `settingsLink` (cible et étape des réglages), `sheets` (fiches DSP). Documente dans `openapi.yaml` que ces champs sont facultatifs et purement d'affichage.
   Régénère les fixtures, `npm test` dans `engine/`.
2. **Ressource `SignalTopology`** (C++, sur le modèle des objets du lot 2) : lit la topologie, expose le modèle générique (`groups`, `nodes`, `buses` avec écrivains et lecteurs calculés, `edges`), `revision`, `capturedAt`, `status` (`running`, `unavailable`, `stale`) et `orphans` (liens écartés, avec la raison). Supprime `SignalGraphSnapshot.qml`. `DspGraph.qml` passe par une ressource `SynthDefGraph(name)`.
3. **Mise en page déduite des bus**, dans `GraphLayout.js` réécrit en fonctions pures (entrée : modèle générique + paramètres ; sortie : géométrie) :
   - une rangée par groupe de premier niveau qui contient des nœuds ;
   - **rail horizontal** pour un bus lu et réécrit par des nœuds successifs d'un même groupe ;
   - **rail vertical** pour tout bus à plusieurs écrivains ou qui relie plusieurs groupes, placé après ses écrivains ; ce qui le lit part de son extrémité ;
   - **dérivation** pour un nœud qui lit le bus d'un rail et écrit un bus relu plus loin sur ce rail ;
   - **sortie matérielle** en puce terminale ;
   - **cycle** (un nœud lit un bus écrit après lui dans l'ordre d'exécution) : liaison de retour marquée ;
   - colonnes : par `alignKey` si présent, sinon par rang d'exécution ;
   - aucune constante de placement : largeur de puce, écarts, hauteur de rangée sont des paramètres venant du thème.
   `GraphInspector.qml` construit *Écrit par* / *Lu par* depuis `buses` ; `GraphActivity.qml` lit `instrumented` (sans indice : tout est « non mesuré »).
4. **Pastilles extensibles.** `GraphBadge.qml` lit son type dans `hints.kind` et cherche les tokens `node<Kind>`, `node<Kind>Bg`, `node<Kind>Line` et un glyphe déclaré à côté ; type absent ou inconnu → pastille générique. Les 21 couleurs actuelles deviennent ces tokens dans `desktop/design/tokens.json` (valeurs actuelles). `tst_notheme` couvre `qml/panels/`.
5. **Zoom par niveau de détail préparé.** Propriété `detailLevel` (`groups`, `nodes`, `detail`) lue par les délégués ; `nodes` reproduit l'affichage actuel. Déplace l'échelle vers la géométrie : positions et tailles multipliées par `zoom`, polices inchangées. Au zoom 1, rendu identique ; le texte ne rétrécit plus.
6. **Déplacement des blocs : ne pas implémenter ici.** Déplacer un bloc modifie le traitement SuperCollider (ordre d'exécution, rattachement à un groupe) : c'est une mutation, traitée par `deplacement-blocs-agent.md`. Dans ce lot, **supprime** les positions locales, « Réorganiser » et le décalage anti-chevauchement du prototype : la carte est toujours la projection de la topologie confirmée. Garde seulement l'identité stable des blocs, dont le déplacement aura besoin.
7. **Navigation clavier et sélection.** Conserve `navigate(kind, id)` en identités stables ; la sélection survit à un redémarrage du moteur.

## Tests

Les fixtures de topologie se fabriquent sans scsynth (JSON) :

- **Sans aucun indice** : la topologie de l'archive, `hints` supprimés, se dessine correctement (rails, sommes, dérivation, sorties).
- **Indices inconnus** : `kind: "inconnu"`, `alignKey` sans libellé → pastille générique, colonne sans en-tête, aucune erreur.
- **Variété** : 1 source ; 20 sources ; 3 sommes ; 2 dérivations sur la même rangée ; un départ parallèle ; un cycle ; une somme sans lecteur ; un groupe vide.
- **Révisions divergentes** : état `stale` affiché, aucun mélange.
- **Lien orphelin** : présent dans `orphans`, absent du dessin, signalé dans l'inspecteur.
- **Redémarrage simulé** (nouveaux numéros scsynth) : sélection rétablie par identité stable.
- **Zéro mutation** pour sélection, repli, zoom, niveau de détail.
- **Plus de position locale** : aucune position de bloc enregistrée hors de la topologie ; « Réorganiser » supprimé.
- **Recherche** dans `desktop/qml/panels/Graph*` et `Signal*` : aucun `"master"`, `"cue"`, `vstReturn`, `mx_`, nom d'étape, chemin `/api/`, ni nombre de colonnes ou de rangées en dur.

## Sortie

Captures du graphe identiques au zoom 1 (Q20 à Q26, 01 à 07 de l'archive rejoués), tests ci-dessus au vert, `ctest` et `npm test` au vert, section « lot 7 » ajoutée à `desktop/docs/restructuration.md`.
