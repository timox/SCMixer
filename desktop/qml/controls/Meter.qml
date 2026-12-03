import QtQuick
import SCMixer.Theme

// Vumètre : RMS en barre, crête en trait ; échelle -60..0 dBFS (valeurs publiées par l'API en dBFS).
Rectangle {
    id: meter
    property real peakDb: -120
    property real rmsDb: -120
    readonly property real floorDb: -60
    ScaleAxis {
        id: axis
        ticks: [meter.floorDb, 0]
        position: db => Math.max(0, Math.min(1, (db - ticks[0]) / (ticks[1] - ticks[0])))
    }

    implicitWidth: 8
    implicitHeight: 120
    radius: Theme.radiusXs
    color: Theme.meterBg

    Rectangle {
        anchors.bottom: parent.bottom
        width: parent.width
        radius: Theme.radiusXs
        height: axis.coordinate(meter.rmsDb, 0, parent.height)
        gradient: Gradient {
            GradientStop { position: 0.0; color: meter.rmsDb > -3 ? Theme.mute : Theme.warn }
            GradientStop { position: 0.35; color: Theme.ok }
            GradientStop { position: 1.0; color: Theme.meterLow }
        }
    }
    Rectangle {
        width: parent.width
        height: 2
        y: axis.coordinate(meter.peakDb, parent.height, 0) - 1
        visible: meter.peakDb > meter.floorDb
        color: meter.peakDb > -1 ? Theme.mute : Theme.text
    }
}
