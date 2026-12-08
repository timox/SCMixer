import QtQuick

ScaleAxis {
    ticks: [0,-6,-12,-24,-48,-60]
    position: function(db) {
        if (db >= 0) return 0
        if (db >= -12) return -db * 0.03
        if (db >= -24) return 0.36 + (-db - 12) * 0.02
        return Math.min(1, 0.60 + (-db - 24) / 90)
    }
    function amplitudeAt(top) {
        if (top >= 1) return 0
        const db = top <= 0.36 ? -top / 0.03 : top <= 0.60 ? -12-(top-0.36)/0.02 : -24-(top-0.60)*90
        return Math.pow(10, db/20)
    }
}
