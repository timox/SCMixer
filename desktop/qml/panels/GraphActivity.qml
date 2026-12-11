import QtQuick

QtObject {
    id: meter
    required property var client
    required property bool active
    required property var nodes
    // Contrat de télémétrie : dix périodes de vumètre sans échantillon périment une mesure.
    readonly property int freshnessMs: 1000
    readonly property real floorDb: -120
    property var samples: new Map()
    property var levels: ({})
    property bool hasSamples: false
    readonly property var addresses: {
        const index = new Map()
        for (const node of nodes) {
            const point = node.hints?.instrumented
            if (!point) continue
            const key = point.event + "/" + point.target
            if (!index.has(key)) index.set(key, [])
            index.get(key).push(node.id)
        }
        return index
    }

    function clear() { samples = new Map(); levels = {}; hasSamples = false }
    function ingest(event, data) {
        const peak = data?.peakDb
        if (!Number.isFinite(peak)) return
        const target = event === "sourceMeter" ? data.sourceId : event === "outputMeter" ? data.output : undefined
        const ids = addresses.get(event + "/" + target)
        if (!ids || (event === "outputMeter" && !["left", "right"].includes(data.channel))) return
        for (const id of ids) {
            const channels = samples.get(id) || new Map()
            channels.set(data.channel || "", {time:Date.now(), sound:peak > floorDb})
            samples.set(id, channels)
        }
        update()
    }
    function update() {
        const cutoff = Date.now() - freshnessMs, next = {}
        for (const [id, channels] of samples) {
            for (const [key, sample] of channels) if (sample.time <= cutoff) channels.delete(key)
            if (!channels.size) { samples.delete(id); continue }
            if (Array.from(channels.values()).some(sample => sample.sound)) next[id] = true
            else if (channels.has("") || (channels.has("left") && channels.has("right"))) next[id] = false
        }
        hasSamples = samples.size > 0
        if (JSON.stringify(levels) !== JSON.stringify(next)) levels = next
    }
    onActiveChanged: if (!active) clear()
    onAddressesChanged: clear()
    onClientChanged: clear()
    property Connections listener: Connections {
        target: meter.active ? meter.client : null
        function onEventReceived(type, data) { meter.ingest(type, data) }
    }
    property Timer expiry: Timer {
        interval: meter.freshnessMs / 10
        repeat: true
        running: meter.active && meter.hasSamples
        onTriggered: meter.update()
    }
}
