import QtQuick
import SCMixer.Resources
import SCMixer.Api

MixerWindow {
    engineLog: EngineLog
    presetsResource: Presets
    benches: Benches
    client: Api
    store: Engine
    curves: CurveMath
    vasio: Vasio
    waveformStream: Waveforms
}
