import QtQuick
import SCMixer.Theme
import "../controls"

// Graduations logarithmiques communes au spectre et aux courbes de réponse.
FontMetrics {
    id: axis
    required property real left
    required property real right
    property var ticks: [20, 50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000]
    font.family: Theme.fontMono
    font.pixelSize: Theme.fontMonoSmall
    readonly property string canvasFont: font.pixelSize + "px '" + font.family + "', monospace"
    readonly property ScaleAxis scale: ScaleAxis {
        ticks: axis.ticks
        position: hz => Math.log(hz / 20) / Math.log(1000)
    }
    function frequencyAt(x) { return 20 * Math.pow(1000,Math.max(0,Math.min(1,(x-left)/(right-left)))) }
    function position(hz) { return scale.coordinate(hz, left, right) }
    readonly property var labels: {
        const placed = []
        const primary = [20, 20000, 1000, 100, 10000]
        const priorities = primary.concat(ticks.filter(hz => !primary.includes(hz)))
        for (const hz of priorities) {
            if (!ticks.includes(hz)) continue
            const text = hz >= 1000 ? (hz / 1000) + "k" : String(hz)
            const width = axis.advanceWidth(text)
            const start = Math.max(left, Math.min(right - width, position(hz) - width / 2))
            const end = start + width
            if (end <= right && placed.every(p => end + 5 <= p.start || start >= p.end + 5))
                placed.push({ hz, text, start, end })
        }
        return placed
    }
}
