import QtQuick
import SCMixer.Theme
import SCMixer.Viz

SpectrumHistory {
    property var sample: null
    fillColor: Theme.bgInset
    Accessible.role: Accessible.Graphic
    Accessible.name: qsTr("Spectrogramme en tiers d’octave. Graves en bas, aigus en haut, présent à droite.")
    onSampleChanged: {
        if (sample) append(sample.bands, !!(sample.clip || sample.over), Theme.accent, Theme.warn)
        else clear()
    }
}
