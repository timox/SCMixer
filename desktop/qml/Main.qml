import QtQuick
import SCMixer.Resources
import SCMixer.Api

MixerWindow {
    signalRouting: SignalRouting
    nodeTree: ScNodes
    engineLog: EngineLog
    presetsResource: Presets
    benches: Benches
    client: Api
    store: Engine
    curves: CurveMath
    vasio: Vasio
    waveformStream: Waveforms
}
