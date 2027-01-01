// Catalogue des événements du WebSocket d'état (/api/ws). Une entrée par type publié.
// Conventions validées le 13 décembre 2026 :
// - un objet modifié s'annonce par `<objet>.changed` avec une charge minimale { id, revision }
//   (plus des champs courts utiles) ; le client relit ou applique l'objet concerné ;
// - `stateChanged` reste l'instantané complet de la connexion et de la compatibilité ; il sera
//   découpé en événements par objet (sources, sorties, presets, catalogue VST3, routage) ;
// - les mesures (`*Meter`, `*Spectrum`, `laneGainReduction`, `outputClip`) sont des flux sans
//   révision : la dernière valeur reçue fait foi.
//
// kind : object (changement d'un objet, révisé), state (instantané complet), status (état d'un
// service), measure (flux de mesure), log (journal).
// id / revision : champs de la charge qui portent l'identité et la révision (null si sans objet).
// emitter : fichier qui produit l'événement. subscribers : abonnés de l'interface Qt.

export const EVENT_CATALOG = Object.freeze({
  stateChanged: {
    kind: 'state',
    id: null,
    revision: null,
    emitter: 'engine/src/api/server.js (session, vstState, vizState, connexion)',
    subscribers: ['ApiClient.cpp', 'StateStore.cpp', 'ScGraphResource.cpp'],
  },
  auditionStopped: {
    kind: 'state',
    id: 'id',
    revision: null,
    emitter: 'engine/src/runtime/engine-process.js',
    subscribers: ['Presets.cpp'],
  },
  modelProbes: {
    kind: 'state',
    id: null,
    revision: null,
    emitter: 'engine/src/api/routes/presets.js',
    subscribers: ['Presets.cpp'],
  },
  'lanes.changed': {
    kind: 'object',
    id: 'laneId',
    revision: 'revision',
    emitter: 'engine/src/runtime/engine-process.js',
    subscribers: ['LaneView.qml'],
  },
  'response.changed': {
    kind: 'object',
    id: 'target',
    revision: 'revision',
    emitter: 'engine/src/runtime/measurements.js',
    subscribers: ['ProcessingResources.cpp'],
  },
  'sources.changed': {
    kind: 'object',
    id: 'id',
    revision: 'revision',
    emitter: 'engine/src/runtime/engine-process.js',
    subscribers: [],
  },
  'outputs.changed': {
    kind: 'object',
    id: 'id',
    revision: 'revision',
    emitter: 'engine/src/runtime/engine-process.js',
    subscribers: [],
  },
  'models.changed': {
    kind: 'object',
    id: 'id',
    revision: 'revision',
    emitter: 'engine/src/api/routes/presets.js',
    subscribers: ['MixerPreview.h', 'CircuitObjectEditor.qml'],
  },
  'componentPresentations.changed': {
    kind: 'object',
    id: 'id',
    revision: 'revision',
    emitter: 'engine/src/api/routes/presets.js',
    subscribers: [],
  },
  'github.changed': {
    kind: 'object',
    id: 'id',
    revision: 'revision',
    emitter: 'engine/src/api/routes/presets.js',
    subscribers: ['MixerPreview.h'],
  },
  'presets.changed': {
    kind: 'object',
    id: 'id',
    revision: 'revision',
    emitter: 'engine/src/api/routes/presets.js',
    subscribers: ['Presets.cpp'],
  },
  'vstCatalog.changed': {
    kind: 'object',
    id: 'id',
    revision: 'revision',
    emitter: 'engine/src/runtime/vst-catalog.js',
    subscribers: ['VstCatalogTab.qml'],
  },
  'routing.changed': {
    kind: 'object',
    id: 'id',
    revision: 'revision',
    emitter: 'engine/src/runtime/engine-process.js',
    subscribers: ['RoutingTab.qml'],
  },
  'dspVariants.changed': {
    kind: 'object',
    id: 'id',
    revision: 'revision',
    emitter: 'engine/src/api/routes/processing-variants.js',
    subscribers: ['DspVariantsResource.cpp', 'LaneView.qml'],
  },
  parametersChanged: {
    kind: 'state',
    id: null,
    revision: null,
    emitter: 'engine/src/runtime/engine-process.js (modèles DSP réellement disponibles)',
    subscribers: ['ApiClient.cpp'],
  },
  engineStateChanged: {
    kind: 'status',
    id: null,
    revision: null,
    emitter: 'engine/src/runtime/engine-process.js',
    subscribers: ['ApiClient.cpp', 'StateStore.cpp', 'ScGraphResource.cpp'],
  },
  engineRuntimeChanged: {
    kind: 'status',
    id: null,
    revision: null,
    emitter: 'engine/src/runtime/meter-relay.js',
    subscribers: ['StateStore.cpp'],
  },
  recordingChanged: {
    kind: 'status',
    id: null,
    revision: null,
    emitter: 'engine/src/runtime/recorder.js',
    subscribers: ['StateStore.cpp'],
  },
  laneRecordingChanged: {
    kind: 'status',
    id: null,
    revision: null,
    emitter: 'engine/src/runtime/engine-process.js',
    subscribers: ['LaneView.qml'],
  },
  analyzerChanged: {
    kind: 'status',
    id: null,
    revision: null,
    emitter: 'engine/src/runtime/analyzer.js',
    subscribers: ['StateStore.cpp'],
  },
  engineLog: {
    kind: 'log',
    id: null,
    revision: null,
    emitter: 'engine/src/runtime/engine-process.js',
    subscribers: ['EngineLog.cpp'],
  },
  sourceMeter: {
    kind: 'measure',
    id: 'source',
    revision: null,
    emitter: 'engine/src/runtime/meter-relay.js',
    subscribers: ['StateStore.cpp', 'LaneView.qml', 'GraphActivity.qml'],
  },
  outputMeter: {
    kind: 'measure',
    id: 'output',
    revision: null,
    emitter: 'engine/src/runtime/meter-relay.js',
    subscribers: ['StateStore.cpp', 'LaneView.qml', 'GraphActivity.qml'],
  },
  outputClip: {
    kind: 'measure',
    id: 'output',
    revision: null,
    emitter: 'engine/src/runtime/meter-relay.js',
    subscribers: ['StateStore.cpp'],
  },
  laneMeter: {
    kind: 'measure',
    id: 'target',
    revision: null,
    emitter: 'engine/src/runtime/meter-relay.js',
    subscribers: ['LaneView.qml'],
  },
  laneGainReduction: {
    kind: 'measure',
    id: 'target',
    revision: null,
    emitter: 'engine/src/runtime/meter-relay.js (cible résolue dans engine-process.js)',
    subscribers: ['LaneView.qml'],
  },
  masterSpectrum: {
    kind: 'measure',
    id: null,
    revision: null,
    emitter: 'engine/src/runtime/meter-relay.js',
    subscribers: ['StateStore.cpp'],
  },
  laneBeat: {
    kind: 'measure',
    id: null,
    revision: null,
    emitter: 'engine/src/runtime/engine-process.js',
    subscribers: ['LaneView.qml'],
  },
  laneSpectrum: {
    kind: 'measure',
    id: 'point',
    revision: null,
    emitter: 'engine/src/runtime/meter-relay.js',
    subscribers: ['LaneView.qml'],
  },
  laneSpectrumPlacement: {
    kind: 'status',
    id: null,
    revision: null,
    emitter: 'engine/src/runtime/engine-process.js (commande, reconstruction ou changement d’insert VST3)',
    subscribers: ['LaneView.qml'],
  },
});

// Un événement d'objet suit la convention `<objet>.changed` et porte son identité et sa révision.
export function eventConventionProblem(name, entry) {
  if (entry.kind !== 'object') return null;
  if (!/^[a-z][A-Za-z]*\.changed$/.test(name)) return `${name} : un objet s'annonce par <objet>.changed.`;
  if (!entry.id || !entry.revision) return `${name} : un événement d'objet porte un identifiant et une révision.`;
  return null;
}
