// Généré depuis engine/openapi.yaml par desktop/tools/gen-routes.mjs.
#pragma once
#include <QString>
#include <QUrl>

namespace ApiRoutes {
struct Operation { QString method; QString path; };

inline Operation getState()
{
    return {QStringLiteral("GET"), QStringLiteral("/api/state")};
}

inline Operation getOpenapiJson()
{
    return {QStringLiteral("GET"), QStringLiteral("/api/openapi.json")};
}

inline Operation getParameters()
{
    return {QStringLiteral("GET"), QStringLiteral("/api/parameters")};
}

inline Operation getEngine()
{
    return {QStringLiteral("GET"), QStringLiteral("/api/engine")};
}

inline Operation getSupercolliderHelpByName(const QString &name)
{
    return {QStringLiteral("GET"), QStringLiteral("/api/supercollider/help/") + QString::fromLatin1(QUrl::toPercentEncoding(name))};
}

inline Operation deleteEngineAudioProbe()
{
    return {QStringLiteral("DELETE"), QStringLiteral("/api/engine/audio/probe")};
}

inline Operation getEngineAudio()
{
    return {QStringLiteral("GET"), QStringLiteral("/api/engine/audio")};
}

inline Operation postEngineAudio()
{
    return {QStringLiteral("POST"), QStringLiteral("/api/engine/audio")};
}

inline Operation putEngineAudio()
{
    return {QStringLiteral("PUT"), QStringLiteral("/api/engine/audio")};
}

inline Operation postEngineStart()
{
    return {QStringLiteral("POST"), QStringLiteral("/api/engine/start")};
}

inline Operation postEngineStop()
{
    return {QStringLiteral("POST"), QStringLiteral("/api/engine/stop")};
}

inline Operation postEngineRestart()
{
    return {QStringLiteral("POST"), QStringLiteral("/api/engine/restart")};
}

inline Operation getRouting()
{
    return {QStringLiteral("GET"), QStringLiteral("/api/routing")};
}

inline Operation getEngineLog()
{
    return {QStringLiteral("GET"), QStringLiteral("/api/engine/log")};
}

inline Operation getProcessingOverview()
{
    return {QStringLiteral("GET"), QStringLiteral("/api/processing/overview")};
}

inline Operation postProcessingReset()
{
    return {QStringLiteral("POST"), QStringLiteral("/api/processing/reset")};
}

inline Operation postProcessingPanic()
{
    return {QStringLiteral("POST"), QStringLiteral("/api/processing/panic")};
}

inline Operation getEngineRuntime()
{
    return {QStringLiteral("GET"), QStringLiteral("/api/engine/runtime")};
}

inline Operation getPluginsCatalog()
{
    return {QStringLiteral("GET"), QStringLiteral("/api/plugins/catalog")};
}

inline Operation putPluginsSettings()
{
    return {QStringLiteral("PUT"), QStringLiteral("/api/plugins/settings")};
}

inline Operation postPluginsBlacklist()
{
    return {QStringLiteral("POST"), QStringLiteral("/api/plugins/blacklist")};
}

inline Operation postPluginsScan()
{
    return {QStringLiteral("POST"), QStringLiteral("/api/plugins/scan")};
}

inline Operation postPluginsCatalogRescan()
{
    return {QStringLiteral("POST"), QStringLiteral("/api/plugins/catalog/rescan")};
}

inline Operation getSourcesByIdInsertsByInstanceIdControls(const QString &id, const QString &instanceId)
{
    return {QStringLiteral("GET"), QStringLiteral("/api/sources/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/inserts/") + QString::fromLatin1(QUrl::toPercentEncoding(instanceId)) + QStringLiteral("/controls")};
}

inline Operation putSourcesByIdInsertsByInstanceIdControlsByIndex(const QString &id, const QString &instanceId, qint64 index)
{
    return {QStringLiteral("PUT"), QStringLiteral("/api/sources/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/inserts/") + QString::fromLatin1(QUrl::toPercentEncoding(instanceId)) + QStringLiteral("/controls/") + QString::number(index)};
}

inline Operation postSourcesByIdInsertsByInstanceIdEditor(const QString &id, const QString &instanceId)
{
    return {QStringLiteral("POST"), QStringLiteral("/api/sources/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/inserts/") + QString::fromLatin1(QUrl::toPercentEncoding(instanceId)) + QStringLiteral("/editor")};
}

inline Operation getPlugins()
{
    return {QStringLiteral("GET"), QStringLiteral("/api/plugins")};
}

inline Operation putSourcesByIdInsertsByInstanceId(const QString &id, const QString &instanceId)
{
    return {QStringLiteral("PUT"), QStringLiteral("/api/sources/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/inserts/") + QString::fromLatin1(QUrl::toPercentEncoding(instanceId))};
}

inline Operation deleteSourcesByIdInsertsByInstanceId(const QString &id, const QString &instanceId)
{
    return {QStringLiteral("DELETE"), QStringLiteral("/api/sources/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/inserts/") + QString::fromLatin1(QUrl::toPercentEncoding(instanceId))};
}

inline Operation getSynthdefsByNameGraph(const QString &name)
{
    return {QStringLiteral("GET"), QStringLiteral("/api/synthdefs/") + QString::fromLatin1(QUrl::toPercentEncoding(name)) + QStringLiteral("/graph")};
}

inline Operation postSignalTopologySpectrum()
{
    return {QStringLiteral("POST"), QStringLiteral("/api/signal-topology/spectrum")};
}

inline Operation postSignalTopologyMovesTargets()
{
    return {QStringLiteral("POST"), QStringLiteral("/api/signal-topology/moves/targets")};
}

inline Operation postSignalTopologyMovesPreview()
{
    return {QStringLiteral("POST"), QStringLiteral("/api/signal-topology/moves/preview")};
}

inline Operation postSignalTopologyMovesApply()
{
    return {QStringLiteral("POST"), QStringLiteral("/api/signal-topology/moves/apply")};
}

inline Operation getSignalTopology()
{
    return {QStringLiteral("GET"), QStringLiteral("/api/signal-topology")};
}

inline Operation getSignalGraph()
{
    return {QStringLiteral("GET"), QStringLiteral("/api/signal-graph")};
}

inline Operation getEngineNodeTree()
{
    return {QStringLiteral("GET"), QStringLiteral("/api/engine/node-tree")};
}

inline Operation postLanes()
{
    return {QStringLiteral("POST"), QStringLiteral("/api/lanes")};
}

inline Operation getLanes()
{
    return {QStringLiteral("GET"), QStringLiteral("/api/lanes")};
}

inline Operation getLanesLimits()
{
    return {QStringLiteral("GET"), QStringLiteral("/api/lanes/limits")};
}

inline Operation getLanesBeat()
{
    return {QStringLiteral("GET"), QStringLiteral("/api/lanes/beat")};
}

inline Operation putLanesBeat()
{
    return {QStringLiteral("PUT"), QStringLiteral("/api/lanes/beat")};
}

inline Operation putLanesBeatWatch()
{
    return {QStringLiteral("PUT"), QStringLiteral("/api/lanes/beat/watch")};
}

inline Operation getLanesSpectrum()
{
    return {QStringLiteral("GET"), QStringLiteral("/api/lanes/spectrum")};
}

inline Operation putLanesSpectrum()
{
    return {QStringLiteral("PUT"), QStringLiteral("/api/lanes/spectrum")};
}

inline Operation postLanesByIdSteps(const QString &id)
{
    return {QStringLiteral("POST"), QStringLiteral("/api/lanes/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/steps")};
}

inline Operation postLanesByIdStepsByStepIdReplace(const QString &id, const QString &stepId)
{
    return {QStringLiteral("POST"), QStringLiteral("/api/lanes/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/steps/") + QString::fromLatin1(QUrl::toPercentEncoding(stepId)) + QStringLiteral("/replace")};
}

inline Operation patchLanesByIdMonitor(const QString &id)
{
    return {QStringLiteral("PATCH"), QStringLiteral("/api/lanes/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/monitor")};
}

inline Operation postLanesByIdUndo(const QString &id)
{
    return {QStringLiteral("POST"), QStringLiteral("/api/lanes/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/undo")};
}

inline Operation postLanesByIdStepsByStepIdRestart(const QString &id, const QString &stepId)
{
    return {QStringLiteral("POST"), QStringLiteral("/api/lanes/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/steps/") + QString::fromLatin1(QUrl::toPercentEncoding(stepId)) + QStringLiteral("/restart")};
}

inline Operation postLanesByIdRenderStart(const QString &id)
{
    return {QStringLiteral("POST"), QStringLiteral("/api/lanes/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/render/start")};
}

inline Operation postLanesByIdRenderStop(const QString &id)
{
    return {QStringLiteral("POST"), QStringLiteral("/api/lanes/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/render/stop")};
}

inline Operation postLanesByIdStepsByStepIdRecordStart(const QString &id, const QString &stepId)
{
    return {QStringLiteral("POST"), QStringLiteral("/api/lanes/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/steps/") + QString::fromLatin1(QUrl::toPercentEncoding(stepId)) + QStringLiteral("/record/start")};
}

inline Operation postLanesByIdStepsByStepIdRecordStop(const QString &id, const QString &stepId)
{
    return {QStringLiteral("POST"), QStringLiteral("/api/lanes/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/steps/") + QString::fromLatin1(QUrl::toPercentEncoding(stepId)) + QStringLiteral("/record/stop")};
}

inline Operation postLanesByIdStepsByStepIdCuts(const QString &id, const QString &stepId)
{
    return {QStringLiteral("POST"), QStringLiteral("/api/lanes/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/steps/") + QString::fromLatin1(QUrl::toPercentEncoding(stepId)) + QStringLiteral("/cuts")};
}

inline Operation deleteLanesByIdStepsByStepIdCuts(const QString &id, const QString &stepId)
{
    return {QStringLiteral("DELETE"), QStringLiteral("/api/lanes/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/steps/") + QString::fromLatin1(QUrl::toPercentEncoding(stepId)) + QStringLiteral("/cuts")};
}

inline Operation patchLanesByIdStepsByStepId(const QString &id, const QString &stepId)
{
    return {QStringLiteral("PATCH"), QStringLiteral("/api/lanes/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/steps/") + QString::fromLatin1(QUrl::toPercentEncoding(stepId))};
}

inline Operation deleteLanesByIdStepsByStepId(const QString &id, const QString &stepId)
{
    return {QStringLiteral("DELETE"), QStringLiteral("/api/lanes/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/steps/") + QString::fromLatin1(QUrl::toPercentEncoding(stepId))};
}

inline Operation putLanesByIdDestinations(const QString &id)
{
    return {QStringLiteral("PUT"), QStringLiteral("/api/lanes/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/destinations")};
}

inline Operation deleteLanesById(const QString &id)
{
    return {QStringLiteral("DELETE"), QStringLiteral("/api/lanes/") + QString::fromLatin1(QUrl::toPercentEncoding(id))};
}

inline Operation patchLanesById(const QString &id)
{
    return {QStringLiteral("PATCH"), QStringLiteral("/api/lanes/") + QString::fromLatin1(QUrl::toPercentEncoding(id))};
}

inline Operation getLanesById(const QString &id)
{
    return {QStringLiteral("GET"), QStringLiteral("/api/lanes/") + QString::fromLatin1(QUrl::toPercentEncoding(id))};
}

inline Operation getSourcesApplications()
{
    return {QStringLiteral("GET"), QStringLiteral("/api/sources/applications")};
}

inline Operation getSources()
{
    return {QStringLiteral("GET"), QStringLiteral("/api/sources")};
}

inline Operation postSources()
{
    return {QStringLiteral("POST"), QStringLiteral("/api/sources")};
}

inline Operation postSourcesPreview()
{
    return {QStringLiteral("POST"), QStringLiteral("/api/sources/preview")};
}

inline Operation getSourcesById(const QString &id)
{
    return {QStringLiteral("GET"), QStringLiteral("/api/sources/") + QString::fromLatin1(QUrl::toPercentEncoding(id))};
}

inline Operation patchSourcesById(const QString &id)
{
    return {QStringLiteral("PATCH"), QStringLiteral("/api/sources/") + QString::fromLatin1(QUrl::toPercentEncoding(id))};
}

inline Operation deleteSourcesById(const QString &id)
{
    return {QStringLiteral("DELETE"), QStringLiteral("/api/sources/") + QString::fromLatin1(QUrl::toPercentEncoding(id))};
}

inline Operation postSourcesByIdFileRestart(const QString &id)
{
    return {QStringLiteral("POST"), QStringLiteral("/api/sources/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/file/restart")};
}

inline Operation putSourcesByIdViz(const QString &id)
{
    return {QStringLiteral("PUT"), QStringLiteral("/api/sources/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/viz")};
}

inline Operation getSourcesByIdResponse(const QString &id)
{
    return {QStringLiteral("GET"), QStringLiteral("/api/sources/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/response")};
}

inline Operation postSourcesByIdResponsePreview(const QString &id)
{
    return {QStringLiteral("POST"), QStringLiteral("/api/sources/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/response/preview")};
}

inline Operation postSourcesByIdProcessingGraphResponsePreview(const QString &id)
{
    return {QStringLiteral("POST"), QStringLiteral("/api/sources/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/processing-graph/response/preview")};
}

inline Operation getSourcesByIdProcessingGraphResponse(const QString &id)
{
    return {QStringLiteral("GET"), QStringLiteral("/api/sources/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/processing-graph/response")};
}

inline Operation getSourcesByIdProcessingGraph(const QString &id)
{
    return {QStringLiteral("GET"), QStringLiteral("/api/sources/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/processing-graph")};
}

inline Operation putSourcesByIdProcessingByStage(const QString &id, const QString &stage)
{
    return {QStringLiteral("PUT"), QStringLiteral("/api/sources/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/processing/") + QString::fromLatin1(QUrl::toPercentEncoding(stage))};
}

inline Operation patchSourcesByIdProcessingByStage(const QString &id, const QString &stage)
{
    return {QStringLiteral("PATCH"), QStringLiteral("/api/sources/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/processing/") + QString::fromLatin1(QUrl::toPercentEncoding(stage))};
}

inline Operation putSourcesByIdProcessingBandCompressorByBand(const QString &id, const QString &band)
{
    return {QStringLiteral("PUT"), QStringLiteral("/api/sources/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/processing/bandCompressor/") + QString::fromLatin1(QUrl::toPercentEncoding(band))};
}

inline Operation patchSourcesByIdProcessingBandCompressorByBand(const QString &id, const QString &band)
{
    return {QStringLiteral("PATCH"), QStringLiteral("/api/sources/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/processing/bandCompressor/") + QString::fromLatin1(QUrl::toPercentEncoding(band))};
}

inline Operation postSourcesByIdProcessingReset(const QString &id)
{
    return {QStringLiteral("POST"), QStringLiteral("/api/sources/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/processing/reset")};
}

inline Operation postSourcesByIdProcessingByStageReset(const QString &id, const QString &stage)
{
    return {QStringLiteral("POST"), QStringLiteral("/api/sources/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/processing/") + QString::fromLatin1(QUrl::toPercentEncoding(stage)) + QStringLiteral("/reset")};
}

inline Operation postSourcesByIdProcessingBandCompressorByBandReset(const QString &id, const QString &band)
{
    return {QStringLiteral("POST"), QStringLiteral("/api/sources/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/processing/bandCompressor/") + QString::fromLatin1(QUrl::toPercentEncoding(band)) + QStringLiteral("/reset")};
}

inline Operation postSourcesByIdProcessingLpResetState(const QString &id)
{
    return {QStringLiteral("POST"), QStringLiteral("/api/sources/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/processing/lp/reset-state")};
}

inline Operation postOutputsCueCopyMaster()
{
    return {QStringLiteral("POST"), QStringLiteral("/api/outputs/cue/copy-master")};
}

inline Operation postOutputsByOutputReset(const QString &output)
{
    return {QStringLiteral("POST"), QStringLiteral("/api/outputs/") + QString::fromLatin1(QUrl::toPercentEncoding(output)) + QStringLiteral("/reset")};
}

inline Operation putOutputsByOutputChannels(const QString &output)
{
    return {QStringLiteral("PUT"), QStringLiteral("/api/outputs/") + QString::fromLatin1(QUrl::toPercentEncoding(output)) + QStringLiteral("/channels")};
}

inline Operation getOutputsPhysical()
{
    return {QStringLiteral("GET"), QStringLiteral("/api/outputs/physical")};
}

inline Operation putOutputsByOutputDestination(const QString &output)
{
    return {QStringLiteral("PUT"), QStringLiteral("/api/outputs/") + QString::fromLatin1(QUrl::toPercentEncoding(output)) + QStringLiteral("/destination")};
}

inline Operation postOutputsByOutputByStageReset(const QString &output, const QString &stage)
{
    return {QStringLiteral("POST"), QStringLiteral("/api/outputs/") + QString::fromLatin1(QUrl::toPercentEncoding(output)) + QStringLiteral("/") + QString::fromLatin1(QUrl::toPercentEncoding(stage)) + QStringLiteral("/reset")};
}

inline Operation putOutputsByOutputByStage(const QString &output, const QString &stage)
{
    return {QStringLiteral("PUT"), QStringLiteral("/api/outputs/") + QString::fromLatin1(QUrl::toPercentEncoding(output)) + QStringLiteral("/") + QString::fromLatin1(QUrl::toPercentEncoding(stage))};
}

inline Operation patchOutputsByOutputByStage(const QString &output, const QString &stage)
{
    return {QStringLiteral("PATCH"), QStringLiteral("/api/outputs/") + QString::fromLatin1(QUrl::toPercentEncoding(output)) + QStringLiteral("/") + QString::fromLatin1(QUrl::toPercentEncoding(stage))};
}

inline Operation getOutputsByOutputResponse(const QString &output)
{
    return {QStringLiteral("GET"), QStringLiteral("/api/outputs/") + QString::fromLatin1(QUrl::toPercentEncoding(output)) + QStringLiteral("/response")};
}

inline Operation postOutputsByOutputResponsePreview(const QString &output)
{
    return {QStringLiteral("POST"), QStringLiteral("/api/outputs/") + QString::fromLatin1(QUrl::toPercentEncoding(output)) + QStringLiteral("/response/preview")};
}

inline Operation postOutputsByOutputProcessingGraphResponsePreview(const QString &output)
{
    return {QStringLiteral("POST"), QStringLiteral("/api/outputs/") + QString::fromLatin1(QUrl::toPercentEncoding(output)) + QStringLiteral("/processing-graph/response/preview")};
}

inline Operation getOutputsByOutputProcessingGraphResponse(const QString &output)
{
    return {QStringLiteral("GET"), QStringLiteral("/api/outputs/") + QString::fromLatin1(QUrl::toPercentEncoding(output)) + QStringLiteral("/processing-graph/response")};
}

inline Operation getOutputsByOutputProcessingGraph(const QString &output)
{
    return {QStringLiteral("GET"), QStringLiteral("/api/outputs/") + QString::fromLatin1(QUrl::toPercentEncoding(output)) + QStringLiteral("/processing-graph")};
}

inline Operation getPresets()
{
    return {QStringLiteral("GET"), QStringLiteral("/api/presets")};
}

inline Operation postPresets()
{
    return {QStringLiteral("POST"), QStringLiteral("/api/presets")};
}

inline Operation deletePresetsById(const QString &id)
{
    return {QStringLiteral("DELETE"), QStringLiteral("/api/presets/") + QString::fromLatin1(QUrl::toPercentEncoding(id))};
}

inline Operation postPresetsByIdSession(const QString &id)
{
    return {QStringLiteral("POST"), QStringLiteral("/api/presets/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/session")};
}

inline Operation getPresetsByIdPortable(const QString &id)
{
    return {QStringLiteral("GET"), QStringLiteral("/api/presets/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/portable")};
}

inline Operation getPresetsByIdMixerPreview(const QString &id)
{
    return {QStringLiteral("GET"), QStringLiteral("/api/presets/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/mixer-preview")};
}

inline Operation getModels()
{
    return {QStringLiteral("GET"), QStringLiteral("/api/models")};
}

inline Operation getModelsById(const QString &id)
{
    return {QStringLiteral("GET"), QStringLiteral("/api/models/") + QString::fromLatin1(QUrl::toPercentEncoding(id))};
}

inline Operation listFaustPrimitives()
{
    return {QStringLiteral("GET"), QStringLiteral("/api/components/primitives")};
}

inline Operation listFaustCompositions()
{
    return {QStringLiteral("GET"), QStringLiteral("/api/components/compositions")};
}

inline Operation publishFaustComposition()
{
    return {QStringLiteral("POST"), QStringLiteral("/api/components/compositions")};
}

inline Operation readComponentDefinition(const QString &id)
{
    return {QStringLiteral("GET"), QStringLiteral("/api/components/") + QString::fromLatin1(QUrl::toPercentEncoding(id))};
}

inline Operation createCircuit()
{
    return {QStringLiteral("POST"), QStringLiteral("/api/models/circuits")};
}

inline Operation readCircuit(const QString &id)
{
    return {QStringLiteral("GET"), QStringLiteral("/api/models/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/circuit")};
}

inline Operation readCircuitModel()
{
    return {QStringLiteral("GET"), QStringLiteral("/api/circuit-model")};
}

inline Operation editCircuitPublicInterface(const QString &id)
{
    return {QStringLiteral("PUT"), QStringLiteral("/api/models/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/circuit/public-interface")};
}

inline Operation editCircuitRouting(const QString &id)
{
    return {QStringLiteral("PATCH"), QStringLiteral("/api/models/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/circuit/routing")};
}

inline Operation insertCircuitComponent(const QString &id)
{
    return {QStringLiteral("POST"), QStringLiteral("/api/models/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/circuit/components")};
}

inline Operation readCircuitComponent(const QString &id, const QString &componentId)
{
    return {QStringLiteral("GET"), QStringLiteral("/api/models/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/circuit/components/") + QString::fromLatin1(QUrl::toPercentEncoding(componentId))};
}

inline Operation editCircuitComponent(const QString &id, const QString &componentId)
{
    return {QStringLiteral("PATCH"), QStringLiteral("/api/models/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/circuit/components/") + QString::fromLatin1(QUrl::toPercentEncoding(componentId))};
}

inline Operation removeCircuitComponent(const QString &id, const QString &componentId)
{
    return {QStringLiteral("DELETE"), QStringLiteral("/api/models/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/circuit/components/") + QString::fromLatin1(QUrl::toPercentEncoding(componentId))};
}

inline Operation readComponentPresentation(const QString &presentationId)
{
    return {QStringLiteral("GET"), QStringLiteral("/api/presentations/") + QString::fromLatin1(QUrl::toPercentEncoding(presentationId))};
}

inline Operation publishComponentPresentation(const QString &id, const QString &componentId)
{
    return {QStringLiteral("POST"), QStringLiteral("/api/models/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/circuit/components/") + QString::fromLatin1(QUrl::toPercentEncoding(componentId)) + QStringLiteral("/presentations")};
}

inline Operation applyComponentPresentation(const QString &id, const QString &componentId)
{
    return {QStringLiteral("PUT"), QStringLiteral("/api/models/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/circuit/components/") + QString::fromLatin1(QUrl::toPercentEncoding(componentId)) + QStringLiteral("/presentation")};
}

inline Operation postModelsByIdAudition(const QString &id)
{
    return {QStringLiteral("POST"), QStringLiteral("/api/models/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/audition")};
}

inline Operation putModelsByIdLayout(const QString &id)
{
    return {QStringLiteral("PUT"), QStringLiteral("/api/models/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/layout")};
}

inline Operation postModelsByIdExport(const QString &id)
{
    return {QStringLiteral("POST"), QStringLiteral("/api/models/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/export")};
}

inline Operation postModelsByIdBuild(const QString &id)
{
    return {QStringLiteral("POST"), QStringLiteral("/api/models/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/build")};
}

inline Operation getGithub()
{
    return {QStringLiteral("GET"), QStringLiteral("/api/github")};
}

inline Operation putGithub()
{
    return {QStringLiteral("PUT"), QStringLiteral("/api/github")};
}

inline Operation putModelsByIdExecutable(const QString &id)
{
    return {QStringLiteral("PUT"), QStringLiteral("/api/models/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/executable")};
}

inline Operation postPresetsByIdApply(const QString &id)
{
    return {QStringLiteral("POST"), QStringLiteral("/api/presets/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/apply")};
}

inline Operation getProcessingVariants()
{
    return {QStringLiteral("GET"), QStringLiteral("/api/processing-variants")};
}

inline Operation postProcessingVariants()
{
    return {QStringLiteral("POST"), QStringLiteral("/api/processing-variants")};
}

inline Operation patchProcessingVariantsById(const QString &id)
{
    return {QStringLiteral("PATCH"), QStringLiteral("/api/processing-variants/") + QString::fromLatin1(QUrl::toPercentEncoding(id))};
}

inline Operation deleteProcessingVariantsById(const QString &id)
{
    return {QStringLiteral("DELETE"), QStringLiteral("/api/processing-variants/") + QString::fromLatin1(QUrl::toPercentEncoding(id))};
}

inline Operation postProcessingVariantsByIdValidate(const QString &id)
{
    return {QStringLiteral("POST"), QStringLiteral("/api/processing-variants/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/validate")};
}

inline Operation patchProcessingVariantsByIdValues(const QString &id)
{
    return {QStringLiteral("PATCH"), QStringLiteral("/api/processing-variants/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/values")};
}

inline Operation postProcessingVariantsByIdApply(const QString &id)
{
    return {QStringLiteral("POST"), QStringLiteral("/api/processing-variants/") + QString::fromLatin1(QUrl::toPercentEncoding(id)) + QStringLiteral("/apply")};
}

inline Operation postBenchesCompressorRun()
{
    return {QStringLiteral("POST"), QStringLiteral("/api/benches/compressor/run")};
}

inline Operation getBenchesEq()
{
    return {QStringLiteral("GET"), QStringLiteral("/api/benches/eq")};
}

inline Operation putBenchesEq()
{
    return {QStringLiteral("PUT"), QStringLiteral("/api/benches/eq")};
}

inline Operation postBenchesEqStart()
{
    return {QStringLiteral("POST"), QStringLiteral("/api/benches/eq/start")};
}

inline Operation postBenchesEqStop()
{
    return {QStringLiteral("POST"), QStringLiteral("/api/benches/eq/stop")};
}

inline Operation getRecording()
{
    return {QStringLiteral("GET"), QStringLiteral("/api/recording")};
}

inline Operation getAnalyzer()
{
    return {QStringLiteral("GET"), QStringLiteral("/api/analyzer")};
}

inline Operation postAnalyzerStart()
{
    return {QStringLiteral("POST"), QStringLiteral("/api/analyzer/start")};
}

inline Operation postAnalyzerStop()
{
    return {QStringLiteral("POST"), QStringLiteral("/api/analyzer/stop")};
}

inline Operation postRecordingStart()
{
    return {QStringLiteral("POST"), QStringLiteral("/api/recording/start")};
}

inline Operation postRecordingPause()
{
    return {QStringLiteral("POST"), QStringLiteral("/api/recording/pause")};
}

inline Operation postRecordingResume()
{
    return {QStringLiteral("POST"), QStringLiteral("/api/recording/resume")};
}

inline Operation postRecordingStop()
{
    return {QStringLiteral("POST"), QStringLiteral("/api/recording/stop")};
}

inline QString vstBeforeStage() { return QStringLiteral("mix"); }
} // namespace ApiRoutes
