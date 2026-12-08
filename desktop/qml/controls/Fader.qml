import QtQuick
import SCMixer.Theme

// Fader vertical : même comportement que le potentiomètre (RangeControl). La saisie du gain est
// dans StripLevels (champ « gain » sous le fader).
RangeControl {
    id: fader
    property var display: null
    function toDisplayValue(amplitude) {
        return display?.kind === "db" ? 20 * Math.log10(amplitude) : amplitude;
    }
    readonly property real convertedValue: toDisplayValue(displayedValue)
    LevelAxis { id: axis }
    readonly property alias levelAxis: axis
    property alias trackTop: track.y
    property alias trackHeight: track.height
    customPosition: display?.kind === "db" ? (v => 1-axis.position(toDisplayValue(v))) : null
    customValue: display?.kind === "db" ? (p => axis.amplitudeAt(1-p)) : null
    formatter: v => display?.kind === "db" ? (v > 0 ? toDisplayValue(v).toLocaleString(Qt.locale(),"f",1) : "−∞") + " dB" : Theme.formatValue(v,unit,stepSize)
    implicitWidth: 70
    implicitHeight: 160
    dragRange: Math.max(40, track.height)

    Rectangle {
        id: track
        anchors.horizontalCenter: parent.horizontalCenter
        y: thumb.height / 2
        width: Theme.sliderTrackHeight
        height: parent.height - thumb.height
        radius: Theme.radiusTag
        color: Theme.meterTrack
    }
    Rectangle {
        id: thumb
        anchors.horizontalCenter: parent.horizontalCenter
        objectName: "fader-thumb"
        y: track.y + (1 - Math.max(0, Math.min(1, fader.position))) * track.height - height / 2
        width: 28
        height: 16
        radius: Theme.radiusSmall
        color: Theme.bgRaised
        border.color: Theme.controlBorder
        Rectangle { anchors.centerIn: parent; width: 18; height: 2; color: fader.enabled ? Theme.accent : Theme.textSecondary }
    }
}
