# Audit quick fail — 27 décembre 2026

Base : `d1ad1c4c4c52189409bf28cfb941e03e1b0f214c`. Périmètre exploré : moteur JS, graphes SC, interface Qt/QML, export portable, tests et chemins de publication TimoxVasio. Recherche textuelle (fallback, retry, boucle, révision, catch, cache, relecture) et lecture des chemins pertinents. Ce n'est pas une preuve d'exhaustivité statique ou dynamique.

## Corrigé dans cette PR

| Emplacement | Mécanisme retiré / exigence |
|---|---|
| `engine/sc/graph.scd`, `engine/sc/lane-splitters.scd`, `engine/src/sc/{lane-splitters,variant-code}.js` | Présence déterminée par la bibliothèque de SynthDefs existante ; compilation nécessaire une seule fois ; pas de deuxième essai avec un graphe alternatif. |
| `engine/src/runtime/impulse-render.js`, `engine/src/session/portable-graph.js` | Pas de rechargement de modules ou de valeur DSP de substitution en cas d'erreur ; même bibliothèque et un seul constructeur. |
| `engine/src/runtime/timoxvasio-client.js` | Publish sans ID, sans GET automatique et sans boucle d'activation/confirmation ; refus d'une version API ou d'une capacité incohérente. Un démarrage de l'hôte est une opération distincte ; une lecture de la nouvelle horloge est nécessaire après engine.start, qui renvoie uniquement accepted. Reconfiguration déjà en cours : refus immédiat. Un refus publié dans l'événement du registre ne déclenche aucun renvoi. |
| `engine/src/runtime/engine-process.js` | Identification scsynth une fois après annonce du PID, refus de muter les sources pendant leur publication initiale, échec explicite si une lecture de graphes est invalidée. |
| `engine/src/runtime/vst-inserts.js`, `engine/src/runtime/vst-catalog.js` | Plus de réouverture automatique après découverte d'une disposition VST3 ; seule la disposition observée enrichit le catalogue existant, une nouvelle insertion est explicite. |
| `engine/src/runtime/mutation-transaction.js`, `engine/src/sc/commands.js` | Pas de rétablissement général des plans fixes inchangés ; seuls les plans susceptibles d'avoir été modifiés sont restaurés. |

## Mécanismes restant à qualifier / supprimer

- `engine-process.js` : `#waitServerProcess` et `#waitReady` interrogent sclang jusqu'à disponibilité ; le watcher tolère plusieurs statuts manquants. Remplacer les interrogations de démarrage par les événements explicitement émis par sclang, sans confondre absence d'une mesure et perte du moteur. À valider avec scsynth réel.
- `mutation-transaction.js` : le changement d'une racine de couloir qui héberge des inserts peut retirer/réinstaller des VST et reconstruire des sondes. Délimiter les nœuds effectivement modifiés et vérifier continuité audio ; la réduction du rollback des plans fixes ne prouve pas cette continuité.
- `desktop/src/ApiDocument.cpp` : lecture différée si une rafale arrive pendant une lecture (`m_pending`), maintien du dernier document avec erreur. À distinguer d'une incohérence masquée et supprimer les relectures automatiques lorsque les événements suffisent.
- `desktop/src/WaveformView.cpp` : délai de reconnexion de la visualisation après rupture de socket. Il ne rejoue pas de commande DSP ; décider explicitement de la politique de reconnexion de flux (pas de mécanisme de réparation sur incohérence).
- `engine/src/runtime/vst-catalog.js` : inventaire persistant historique et interrogation de métadonnées lors d'une insertion. Vérifier le contrat de fraîcheur du catalogue avant d'éliminer d'autres lectures.
- `engine/src/runtime/lane-render.js` : retries de suppression du répertoire temporaire (nettoyage, pas réexécution DSP). `variant-formula.js` et `MaquetteEditor.h` utilisent le mot fallback pour une valeur de formule explicite / présentation, pas un chemin de traitement de secours.

## Mesures et limites

Bancs reproductibles ajoutés dans `engine/tools/benchmark-lane-library.mjs` et `benchmark-lane-planning.mjs`. Sur le banc précédent (SuperCollider Linux 3.13), à chaud 20 passages : compilation 1058,495 ms avant / 1,411 ms après, 160 définitions / 0. À froid : 235,727 ms / 51,188 ms. Ces mesures concernent le chargement de définitions, non le délai complet dans l'atelier ni le CPU temps réel. L'absence de décrochage sur Windows/ASIO et les performances d'un standalone généré exigent un essai matériel ; ne pas assimiler succès des tests de commande à cette mesure.
