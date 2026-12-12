# Pilotage par les événements · rapport du lot 0 (vérification)

Consigne : `assets/design-system/consignes-agents/pilotage-evenements-agent.md`. Code examiné : `main@5c5fc7c`. Rien n'a été modifié. Les vérifications portent sur le code, l'application n'a pas été lancée.

## ⚙ Points qui demandent une décision de l'utilisateur

- **Conventions des événements** (lot 1) : `<objet>.changed` avec la charge `{ id, revision }`, et `stateChanged` conservé pour la connexion.
- **Routage lu par le moteur plutôt que par l'interface** (V7). C'est plus urgent que prévu : l'onglet Routage réinterroge TimoxVasio à **chaque** `stateChanged` quand il est visible (voir V7).
- **Événements de TimoxVasio** (V11) : à porter dans le dépôt TimoxVasio.
- **Retrait des boutons « Actualiser »** (Presets, Routage).

## Écarts

| # | Résultat | Preuve |
|---|---|---|
| V1 | **Vérifié.** `statePayload` regroupe moteur, sources, sorties, enregistrement et analyseur (`engine/src/api/routes/engine.js:13-25`). Il est envoyé sur `session`, `vstState` et `vizState` (`server.js:114-116`), sans révision. `StateStore::applyState` réapplique tout et émet tous ses signaux, dont `engineChanged`, à chaque fois (`desktop/src/StateStore.cpp:34-69`). | code |
| V2 | **Vérifié.** Voir E1 dans `couloirs-carte-2026-12-12/rapport-lot-0.md`. | `LaneView.qml:41-58, 466-470` |
| V3 | **Vérifié et aggravé** : réponse appliquée, puis relecture, puis relecture sur l'événement. Voir E2. | `LaneView.qml:256-310` |
| V4 | **Infirmé pour l'état.** `Presets::mutate` n'applique pas la réponse : l'état arrive par `stateChanged`. En revanche, la **liste** des presets est relue après chaque commande (`desktop/src/Presets.cpp:58-70`), faute d'événement (voir V6). | code |
| V5 | **Infirmé pour le succès.** `GraphMovePanel` ne relit la ressource qu'en cas de conflit (l. 44-47) ou de non-confirmation (l. 108). | code |
| V6 | **Vérifié.** Relecture à l'affichage (`PresetsTab.qml:14`) et bouton « Actualiser » (l. 34). Aucun événement de presets. | code |
| V7 | **Vérifié, avec un effet de plus.** `vasio.refresh(apiUrl, pid)` à l'affichage, par « Actualiser » et sur `onEngineChanged` (`RoutingTab.qml:28-33, 62-74`). Or `applyState` émet `engineChanged` à chaque `stateChanged` (V1) : tant que l'onglet est visible, **chaque changement de session déclenche une requête vers l'API de TimoxVasio**. | code |
| V8 | **Vérifié.** `Timer` de 800 ms, répété tant que `doc.scanning` (`VstCatalogTab.qml:64-69`). | code |
| V9 | **À compléter.** Non examiné en détail : `DspVariantsTab.qml`, `DspHelpArticle.qml`, `DspVariantActions.qml`, `LogTab.qml`. | — |
| V10 | **Vérifié** (le coût reste à mesurer). `setMeter` émet `dataChanged` avec `{PeakDbRole, RmsDbRole}` (`SourceListModel.cpp:118-126`). `ProcessingTab` y répond par `refresh()` (l. 69), qui sérialise deux sources en JSON (l. 38 et 58) à chaque mesure, sans filtrer les rôles. | code |
| V11 | **Vérifié.** `poll: 250` (`timoxvasio-client.js:288`) ; boucles l. 514-570 et `#waitState` l. 763-772. L'existence d'événements côté TimoxVasio reste à établir dans ce dépôt-là. | code |
| V12 | **Vérifié.** Un `setInterval` appelle `tick()` (`recorder.js:227-233`), qui appelle `#changed()` à chaque tick pendant l'enregistrement (l. 164-175). | code |
| V13 | **Vérifié : la surveillance est légitime.** scsynth est démarré par sclang, pas par Node : seul sclang est un enfant (`engine-process.js:100`, `lang.on('exit')` l. 782). Aucun événement de fin n'est disponible pour scsynth, d'où la surveillance du PID (`process-supervisor.js:75-82`, `engine-process.js:917-925`). À documenter sur la ligne. | code |

## Minuteurs

| Minuteur | Nature | Relit l'état ? |
|---|---|---|
| `StripChainMap.qml:21` (150 ms) | anti-rebond | oui, relecture de ressource après changement |
| `ProcessingOverview.qml:23` (120 ms) | anti-rebond | oui, à l'affichage |
| `ProcessingWorkspace.qml:137` (150 ms) | anti-rebond | oui, sur `processing` / `variants` |
| `StageResponse.qml:19`, `ResponsePanel.qml:66` (150 ms) | anti-rebond | chargement de courbe |
| `SourceDialog.qml:207` (120 ms) | anti-rebond | à préciser |
| `GraphActivity.qml:58` | fraîcheur des mesures | non |
| `LaneView.qml:90` (100 ms) | anti-rebond d'envoi (spectre) | non |
| `LaneView.qml:205` (0 ms) | report d'exécution | non |
| **`StageSpectrumProbe.qml:65` (180 ms)** | **mesure demandée en boucle** (`measureSpectrum` puis `next.start()`, l. 44-59) | hors liste de la consigne : interrogation d'une mesure tant que la sonde est ouverte, candidate à un événement de mesure |
| `VstCatalogTab.qml:64` (800 ms) | **interrogation** | oui (V8) |
| `ClipIndicator`, `CodeView`, `ConfirmButton`, `ErrorBanner`, `GraphMovePanel` (délai, toast) | présentation | non |
| `ApiClient` `m_reconnect`, `WaveformView` `m_retry` | reconnexion | non |
| `main.cpp:91, 188` | outil de capture | non |
| Moteur : `recorder.js:229`, `process-supervisor.js:77` | V12, V13 | — |

## Verdict

| Lot | Verdict | Condition |
|---|---|---|
| 1 · Catalogue des événements | **GO** | Conventions à soumettre avant le lot 2. |
| 2 · Mises à jour ciblées | **NO-GO** en attendant | Conventions validées. La partie Couloirs relève de la carte. V10 peut se faire tout de suite (filtrer les rôles de mesure). |
| 3 · Événements manquants | **NO-GO** en attendant | Décision sur V7 et sur le retrait des boutons « Actualiser ». |
| 4 · Côté moteur | **GO** pour V12 et V13 (commentaire) | V11 dépend de TimoxVasio. |
