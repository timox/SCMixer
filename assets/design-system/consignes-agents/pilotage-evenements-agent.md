# Consigne agent · SCMixer piloté par les événements

Décision de l'utilisateur du 12 décembre 2026 : **SCMixer suit une logique pilotée par les événements** (*event-driven*). Le moteur annonce chaque changement d'état ; l'interface applique ces annonces et ne va pas chercher l'état d'elle-même.

Cette consigne vaut pour **toute l'application**. Pour la vue Couloirs, `carte-couloirs-agent.md` en applique déjà le principe ; les deux chantiers se coordonnent sur `lanes.changed` (lot 2 ci-dessous).

La règle du 27 décembre 2026 dans [AGENTS.md](../../../AGENTS.md#règles-impératives--traitement-unique-quick-fail-événements) prime sur les lots historiques, notamment pour la publication TimoxVasio.

## Le principe

1. **Le moteur est la seule source de vérité.** Tout changement d'état de la session, du moteur, du routage, des catalogues ou des mesures donne lieu à un **événement** sur le canal WebSocket existant (`engine/src/api/server.js`, `attachWebSocket`).
2. **Un événement dit ce qui a changé** : un type, l'identifiant de l'objet et une **révision** croissante. Exemple déjà en place : `lanes.changed { laneId, revision }`, `response.changed { target, revision }`.
3. **L'interface applique, elle ne rafraîchit pas.** Elle met à jour l'objet désigné et ignore une révision déjà connue. Elle ne relit pas tout pour un changement local.
4. **Une commande ne met pas l'affichage à jour par sa réponse.** Après un `POST` / `PATCH` / `DELETE`, la réponse sert à afficher un refus ou à préparer l'annulation ; l'affichage change à l'arrivée de l'événement. Ainsi, une modification faite ailleurs (autre fenêtre, API, preset, TimoxVasio) s'affiche de la même façon.
5. **Aucune interrogation périodique de l'état.** Un minuteur n'est permis que pour : regrouper des événements rapprochés (anti-rebond), limiter la fréquence d'affichage, faire vieillir un affichage (fraîcheur d'une mesure), ou attendre une ressource extérieure qui ne publie pas d'événement (à documenter sur la ligne, avec la raison).
6. **Reconnexion** (décision du 27 décembre 2026, `AGENTS.md`) : une ouverture par demande explicite ; l'échec est terminal et sa cause est affichée. Aucun minuteur de reconnexion. L'état initial est envoyé par le WebSocket, sans GET état ; le catalogue initial est chargé une fois. Le flux d'onde ouvre à la première vue abonnée et ferme au dernier désabonnement ; si une ouverture ou le flux échoue, seule une nouvelle demande explicite (reconnexion ou nouvel abonnement) ouvre le socket.
7. **Ce qui ne change pas** : les algorithmes DSP, les SynthDefs, le contrat des routes existantes. On ajoute des événements, on ne casse pas les lectures, qui restent utiles à la reconnexion et aux tests.

## Ce qui existe déjà (relevé sur `main@5c5fc7c`, à confirmer à l'étape 0)

| Élément | Où |
|---|---|
| Canal d'événements WebSocket, relais des événements du moteur | `engine/src/api/server.js` l. 107–125 |
| Événements relayés : `lanes.changed`, `response.changed`, `stateChanged` (sur `session`, `vstState`, `vizState`), `engineStateChanged`, `engineRuntimeChanged`, mesures (`sourceMeter`, `outputMeter`, `laneMeter`…), `engineLog`, `recordingChanged`, `analyzerChanged` | idem |
| État complet envoyé à chaque connexion | `server.js` l. 131 |
| Magasin d'état côté Qt qui applique les événements | `desktop/src/StateStore.cpp` `applyEvent` (l. 71 et suiv.) |
| Abonnés directs : `ProcessingResources.cpp`, `ScGraphResource.cpp`, `Sources.cpp`, `EngineLog.cpp`, `LaneView.qml`, `GraphActivity.qml` | — |

La base est bonne : il s'agit de **compléter et de resserrer**, pas de refaire.

## Étape 0 · Vérification (obligatoire, avant toute modification)

Vérifie chaque écart ci-dessous dans le code et, quand c'est possible, dans l'application lancée. Écris le résultat dans `docs/design/pilotage-evenements/rapport-lot-0.md`, sous forme de tableau **écart · vérifié / infirmé · preuve (fichier:ligne, mesure)**. Un écart infirmé ne se corrige pas.

### Événements trop larges

| # | Écart | Où regarder |
|---|---|---|
| V1 | `stateChanged` transporte **tout l'état** (toutes les sources, sorties, enregistrement, analyseur) à chaque changement de session, de VST ou de visualisation, sans révision ni désignation de l'objet changé. Chaque abonné compare ou réapplique tout. | `engine/src/api/routes/engine.js` `statePayload` l. 13–25 ; `server.js` l. 114–116 ; `StateStore::applyState` |
| V2 | Sur `lanes.changed`, la vue Couloirs relit **tous** les couloirs et compare les JSON entiers, alors que l'événement désigne un couloir et une révision. | `desktop/qml/panels/LaneView.qml` l. 41–58 et 466–470 |

### Relectures après commande

| # | Écart | Où regarder |
|---|---|---|
| V3 | La vue Couloirs relit tout dans le rappel de chaque commande, **en plus** de la relecture déclenchée par l'événement. | `LaneView.qml` `mutate()` l. 256–310 |
| V4 | La route des presets répond avec l'état complet ; vérifier si l'interface l'applique directement au lieu d'attendre `stateChanged`. | `engine/src/api/routes/presets.js` l. 45 ; client des presets |
| V5 | Le déplacement d'un bloc relit la ressource quand le moteur ne confirme pas. Relève si c'est le seul cas (refus) ou s'il relit aussi en cas de succès. | `desktop/qml/panels/GraphMovePanel.qml` l. 46 et 108 |

### Données sans événement (lues à l'affichage ou à la demande)

| # | Écart | Où regarder |
|---|---|---|
| V6 | **Presets** : aucun événement ; relus à l'affichage de l'onglet, et un bouton « Actualiser » existe. | `desktop/qml/tabs/PresetsTab.qml` l. 14 et 34 |
| V7 | **Routage TimoxVasio et sorties physiques** : l'interface interroge **directement l'API de TimoxVasio** (`vasio.refresh(apiUrl, pid)`), à l'affichage, sur `engineChanged`, et par un bouton « Actualiser ». | `desktop/qml/tabs/RoutingTab.qml` l. 29–33, 62–74 |
| V8 | **Catalogue VST3** : pendant un balayage, l'onglet relit le catalogue **toutes les 800 ms**. | `desktop/qml/tabs/VstCatalogTab.qml` l. 61–67 |
| V9 | **Variantes DSP, aide, journal** : relus à l'ouverture ou par un bouton. Relève lesquels peuvent changer sans action de l'utilisateur dans la vue. | `DspVariantsTab.qml` l. 92–97, `DspHelpArticle.qml`, `DspVariantActions.qml`, `LogTab.qml` l. 110 |

### Coût des réactions

| # | Écart | Où regarder |
|---|---|---|
| V10 | Chaque vumètre de source émet `dataChanged` sur le modèle des sources ; l'onglet Traitements y répond par `refresh()`, qui sérialise les réglages de la source en JSON pour les comparer. Cela s'exécute **au rythme des mesures**. Mesure le coût (appels par seconde avec 30 sources). | `desktop/src/SourceListModel.cpp` l. 118–126 ; `desktop/qml/tabs/ProcessingTab.qml` l. 42–70 |

### Côté moteur

| # | Écart | Où regarder |
|---|---|---|
| V11 | Le client TimoxVasio **interroge l'état de TimoxVasio toutes les 250 ms** pendant l'activation du routage et dans `#waitState`. À établir : TimoxVasio publie-t-il des événements (WebSocket, SSE) ? | `engine/src/runtime/timoxvasio-client.js` l. 288, 515–535, 560–570, 762–772 ; API de TimoxVasio |
| V12 | L'enregistreur vérifie chaque seconde la taille et l'espace disque, puis émet `recordingChanged` **à chaque tick**, même sans changement visible. | `engine/src/runtime/recorder.js` l. 163–175 et 227–232 |
| V13 | La surveillance de scsynth vérifie périodiquement que le PID est vivant. À établir : scsynth est-il un processus enfant (événement `exit` disponible) ou un processus rattaché ? | `engine/src/runtime/process-supervisor.js` l. 70–80 |

### Minuteurs légitimes (à confirmer, pas à changer)

Anti-rebonds : `StripChainMap.qml` (150 ms), `ProcessingOverview.qml` (120 ms), `ProcessingWorkspace.qml` (150 ms). Fraîcheur des mesures : `GraphActivity.qml` (`expiry`). Outil de capture : `desktop/src/main.cpp` `captureTabs`. Confirme pour chacun qu'il ne relit pas l'état.

Termine l'étape 0 par la **liste complète** des endroits qui relisent l'état (recherche de `refresh(`, `request(` hors commandes, `Timer`, `QTimer`, `setInterval`, `sleep(`), même hors de ce tableau, et par un verdict **GO / NO-GO** pour chaque lot.

## Lot 1 · Catalogue des événements

Écris `docs/design/pilotage-evenements/evenements.md` : pour chaque événement existant et proposé, son nom, sa charge (champs, types), sa révision, son émetteur (fichier), ses abonnés. Ajoute au contrat (`engine/src/contract/`) la description de ces charges et un test qui vérifie que chaque `send(...)` de `server.js` correspond à une entrée du catalogue.

Conventions proposées, **à soumettre à l'utilisateur avant le lot 2** :
- nom `<objet>.changed` (comme `lanes.changed`), charge `{ id, revision }` minimale, plus les champs utiles quand ils sont petits ;
- `stateChanged` conservé pour la connexion et la compatibilité, et découpé ensuite en événements par objet (`sources.changed`, `outputs.changed`, `presets.changed`, `vstCatalog.changed`, `routing.changed`…).

## Lot 2 · Mises à jour ciblées dans l'interface

- **Couloirs** (V2, V3) : traité par `carte-couloirs-agent.md` (lot 1 de cette consigne-là). Ne le refais pas ; vérifie seulement qu'il suit le catalogue.
- **Sources et sorties** (V1) : une fois les événements par objet disponibles, `StateStore` met à jour la ligne concernée du modèle au lieu de réappliquer tout l'état.
- **Commandes** (V3, V4, V5) : retire l'application de la réponse ou la relecture après succès ; garde l'affichage du refus et l'annulation.
- **Coût** (V10) : l'onglet Traitements ne réagit qu'aux rôles qui le concernent (pas `PeakDbRole` / `RmsDbRole`).

## Lot 3 · Événements manquants

Pour V6 (presets), V8 (catalogue VST3), V9 (variantes DSP s'il y a lieu) : le moteur émet l'événement à chaque changement, l'interface l'applique, et la relecture périodique (800 ms) disparaît. Les boutons « Actualiser » deviennent inutiles : propose leur retrait à l'utilisateur, ne les retire pas sans accord.

Pour **V7 (routage)** : l'interface ne devrait pas interroger TimoxVasio elle-même. Le moteur, qui est déjà client de TimoxVasio, publie `routing.changed` et l'interface l'écoute. C'est un changement d'architecture : **présente-le à l'utilisateur avec ses conséquences avant de le faire**.

## Lot 4 · Côté moteur

- **V12** : n'émettre `recordingChanged` que si un champ affiché change (durée arrondie à la seconde, octets, état). La vérification d'espace disque reste périodique : elle surveille une ressource extérieure.
- **V13** : si scsynth est un processus enfant, s'appuyer sur son événement de fin ; sinon garder la surveillance et le documenter sur la ligne.
- **V11** : voir ⚙ ci-dessous.

## ⚙ Points qui demandent une décision (à signaler, pas à trancher)

- **Conventions de nommage et de charge** des événements (lot 1).
- **Routage TimoxVasio lu par le moteur plutôt que par l'interface** (V7).
- **Événements de TimoxVasio** (V11) : remplacer l'interrogation à 250 ms par une écoute suppose que TimoxVasio publie des événements. Ce serait une évolution du dépôt TimoxVasio, pas de SCMixer. Décris le besoin (quels changements, quelle charge) pour que l'utilisateur le porte côté TimoxVasio.
- **Retrait des boutons « Actualiser »** (lot 3).

## Règles de travail

- Vérifications avant commit selon `AGENTS.md` : `npm run format`, `npm run lint`, `npm test` dans `engine/`, `node --test desktop/tests/*.mjs`, `clang-format` pour le C++.
- Une branche par lot, commits en français à l'impératif, pas de push sur `main`, pas de merge.
- Chaque lot a un test qui prouve le comportement piloté par les événements : un changement fait **hors de la vue** (appel d'API direct) s'affiche sans action de l'utilisateur, et une commande refusée ne laisse aucun état affiché.
- Rapport par lot dans `docs/design/pilotage-evenements/` (`rapport-lot-0.md`, `rapport-lot-1.md`…), points ⚙ en tête.
