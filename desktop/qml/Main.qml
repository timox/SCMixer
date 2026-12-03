import QtQuick
import SCMixer.Api

MixerWindow {
    client: Api
    store: Engine
    curves: CurveMath
    vasio: Vasio
    waveformStream: Waveforms
}
