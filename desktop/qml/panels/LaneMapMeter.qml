import QtQuick
import SCMixer.Theme
import "../controls"

// Vumètre d'une mesure de la carte : une barre RMS par canal, la crête de l'ensemble en trait, tenue une seconde
// et demie. Même échelle que les tranches de la console.
Item {
    id: meter
    property var levels: []
    property real peakDb: NaN
    property var channelName: index => String(index + 1)
    property real heldPeakDb: -120
    readonly property real slot: levels.length ? (width - graduation.width) / levels.length : 0
    onPeakDbChanged: {
        const now = Number.isFinite(peakDb) ? peakDb : -120
        if (now >= heldPeakDb) { heldPeakDb = now; hold.restart() }
        else if (!hold.running) heldPeakDb = now
    }
    Timer { id: hold; interval: 1500; onTriggered: meter.heldPeakDb = Number.isFinite(meter.peakDb) ? meter.peakDb : -120 }
    LevelAxis { id: axis }
    TextMetrics { id: names; font.pixelSize: Theme.fontMonoTiny; text: "G" }
    Item {
        id: graduation
        width: 26
        height: Math.max(0, meter.height - names.height)
        Repeater {
            model: axis.ticks
            delegate: Text {
                required property real modelData
                // Une petite carte ne garde que les repères utiles.
                visible: graduation.height > 90 || [0, -12, -24, -60].includes(modelData)
                anchors.right: parent.right
                y: Math.max(0, Math.min(graduation.height - height, axis.coordinate(modelData, 0, graduation.height) - height / 2))
                text: String(modelData).replace("-", "−")
                color: modelData === 0 ? Theme.textPrimary : Theme.textMuted
                font.family: Theme.fontMono
                font.pixelSize: Theme.fontMonoTiny
            }
        }
    }
    Repeater {
        model: meter.levels.length
        delegate: Item {
            id: channel
            required property int index
            x: graduation.width + index * meter.slot + Theme.space1
            width: Math.max(2, meter.slot - Theme.space1)
            height: meter.height
            Meter {
                objectName: "lane-meter-bar-" + channel.index
                width: Math.min(parent.width, Theme.space4)
                anchors.horizontalCenter: parent.horizontalCenter
                height: Math.max(0, parent.height - name.height)
                meterModel: ({levels: {source: {rmsDb: meter.levels[channel.index] ?? -120, peakDb: meter.heldPeakDb}}})
            }
            Text {
                id: name
                anchors.bottom: parent.bottom
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                text: meter.channelName(channel.index)
                color: Theme.textSecondary
                font.pixelSize: Theme.fontMonoTiny
            }
        }
    }
}
