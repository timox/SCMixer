import QtQuick
import SCMixer.Theme

// Fader vertical : même comportement que le potentiomètre (RangeControl).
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
    dragRange: Math.max(40, height - 34)

    Rectangle {
        id: track
        anchors.horizontalCenter: parent.horizontalCenter
        y: 8
        width: 4
        height: parent.height - 34
        radius: Theme.radiusTag
        color: Theme.borderStrong
    }
    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        objectName: "fader-thumb"
        y: track.y + (1 - Math.max(0, Math.min(1, fader.position))) * track.height - height / 2
        width: 28
        height: 16
        radius: Theme.radiusSmall
        color: Theme.bgRaised
        border.color: fader.enabled ? Theme.accent : Theme.textSecondary
        Rectangle { anchors.centerIn: parent; width: 18; height: 2; color: Theme.textPrimary }
    }
    TextInput {
        id: field
        objectName: "fader-readout"
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        activeFocusOnTab: true
        Accessible.name: fader.label || qsTr("Volume en dB")
        selectByMouse: true
        property bool invalid: false
        color: invalid ? Theme.stateDangerText : activeFocus ? Theme.focusRing : Theme.textPrimary
        font.family: Theme.fontMono
        font.pixelSize: Theme.fontMonoNormal
        Binding on text {
            when: !field.activeFocus
            value: fader.valueText
            restoreMode: Binding.RestoreNone
        }
        onActiveFocusChanged: if (activeFocus) {
            text = fader.display?.kind === "db" ? (fader.confirmedValue === 0 ? "−∞" : String(fader.convertedValue)) : String(fader.confirmedValue)
            selectAll()
            invalid = false
        }
        onAccepted: {
            const raw = text.trim().replace(",",".").replace("−","-").replace(/\s*dB$/i,"")
            const n = raw === "-∞" ? -Infinity : Number(raw)
            const v = fader.display?.kind === "db" ? Math.pow(10,n/20) : n
            invalid = !raw || !Number.isFinite(v) || v < fader.from || v > fader.to
            if (!invalid) { fader.moved(v); focus = false }
        }
        onTextEdited: invalid = false
        Keys.onEscapePressed: { invalid = false; focus = false }
    }
}
