import QtQuick
import SCMixer.Resources
import SCMixer.Api

MixerWindow {
    presetsResource: Presets
    benches: Benches
    client: Api
    store: Engine
    curves: CurveMath
    vasio: Vasio
    waveformStream: Waveforms
}
