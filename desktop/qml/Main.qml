import QtQuick
import SCMixer.Resources
import SCMixer.Api

MixerWindow {
    benches: Benches
    client: Api
    store: Engine
    curves: CurveMath
    vasio: Vasio
    waveformStream: Waveforms
}
