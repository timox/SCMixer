# Catalogue des événements du WebSocket d'état

Source de vérité : `engine/src/contract/events.js`. Les charges détaillées sont dans `engine/openapi.yaml` (`x-websocket.events`). `engine/tests/events-catalog.test.js` vérifie que le catalogue, l'OpenAPI, les `send(...)` de `server.js`, les types du relais de mesures et les abonnés Qt concordent.

## Conventions (validées le 13 décembre 2026)

- Un objet modifié s'annonce par **`<objet>.changed`**, avec une charge minimale **`{ id, revision }`**, plus des champs courts utiles. Le client relit ou applique l'objet concerné.
- **`stateChanged`** reste l'instantané complet, envoyé à la connexion et gardé pour la compatibilité. Il sera découpé en événements par objet : `sources.changed`, `outputs.changed`, `presets.changed`, `vstCatalog.changed`, `routing.changed`.
- Les **mesures** sont des flux sans révision : la dernière valeur reçue fait foi.

## Événements existants

| Événement | Nature | Identité · révision | Émetteur | Abonnés Qt |
|---|---|---|---|---|
| `stateChanged` | instantané | — | `server.js` (session, vstState, vizState, connexion) | ApiClient, StateStore, Sources, ScGraphResource |
| `lanes.changed` | objet | `laneId` · `revision` | `engine-process.js` | LaneView.qml |
| `response.changed` | objet | `target` · `revision` | `measurements.js` | ProcessingResources |
| `sources.changed` | objet | `id` · `revision` (génération de session), `removed` à la suppression | `engine-process.js` | — (le magasin Qt suit `stateChanged`, ligne par ligne) |
| `outputs.changed` | objet | `id` · `revision` (génération de session) | `engine-process.js` | — |
| `presets.changed` | objet | `id` · `revision`, `removed` à la suppression | `routes/presets.js` | Presets |
| `vstCatalog.changed` | objet | `id` (`catalog`) · `revision`, `scanning` | `vst-catalog.js` | VstCatalogTab.qml |
| `routing.changed` | objet | `id` (`routing`) · `revision` | `engine-process.js` | RoutingTab.qml (relit `GET /api/routing`) |
| `dspVariants.changed` | objet | `id` (`portée.étage`) · `revision`, `variantId`, `removed` | `routes/processing-variants.js` | DspVariantsResource |
| `engineStateChanged` | statut | — | `engine-process.js` | ApiClient, StateStore, ScGraphResource |
| `engineRuntimeChanged` | statut, ~1 Hz | — | `meter-relay.js` | StateStore |
| `recordingChanged` | statut | — | `recorder.js` | StateStore |
| `analyzerChanged` | statut | — | `analyzer.js` | StateStore |
| `engineLog` | journal | — | `engine-process.js` | EngineLog |
| `sourceMeter` | mesure, 10 Hz | `source` | `meter-relay.js` | StateStore, LaneView.qml, GraphActivity.qml |
| `outputMeter` | mesure, 10 Hz | `output` | `meter-relay.js` | StateStore, LaneView.qml, GraphActivity.qml |
| `outputClip` | mesure | `output` | `meter-relay.js` | StateStore |
| `laneMeter` | mesure, 10 Hz | `target` | `meter-relay.js` | LaneView.qml |
| `laneGainReduction` | mesure | `target` | `meter-relay.js`, cible résolue dans `engine-process.js` | LaneView.qml |
| `masterSpectrum` | mesure, 15 Hz | — | `meter-relay.js` | StateStore |
| `laneSpectrum` | mesure, 15 Hz | `point` | `meter-relay.js` | LaneView.qml |
| `laneSpectrumPlacement` | statut, résultat de placement ou cause d’arrêt | — | `engine-process.js` | LaneView.qml |

## Événements proposés (lots 2 et 3)

| Événement | Charge | Remplace |
|---|---|---|
