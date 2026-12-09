import QtQuick
import SCMixer.Resources
import SCMixer.Api

MixerWindow {
    signalTopology: SignalTopology
    nodeTree: ScNodes
    analyzerResource: Analyzer
    recordingResource: Recording
    engineLog: EngineLog
    processingResources: Processing
    apiDescription: ApiDescription
    overviewResource: Overview
    engineCommands: EngineCommands
    vstInserts: Inserts
    dspLibrary: DspLibrary
    sourceCommands: Sources
    presetsResource: Presets
    physicalOutputs: PhysicalOutputs
    benches: Benches
    client: Api
    store: Engine
    curves: CurveMath
    vasio: Vasio
    waveformStream: Waveforms
}
