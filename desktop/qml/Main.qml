import QtQuick
import SCMixer.Resources
import SCMixer.Api

MixerWindow {
    showCircuitHome: !Qt.application.arguments.includes("--capture")
    analyzerResource: Analyzer
    recordingResource: Recording
    engineLog: EngineLog
    processingResources: Processing
    apiDescription: ApiDescription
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
