import QtQuick

QtObject {
    id: meter
    required property var client
    required property bool active
    // Le contrat des vumètres est à 10 Hz. Après dix périodes sans valeur, le relevé est périmé.
    readonly property int freshnessMs: 1000
    readonly property real floorDb: -120
    property var samples: new Map()
    property var levels: ({})
    property bool hasSamples: false

    function clear() {
        samples.clear();
        levels = {};
        hasSamples = false;
    }
    function ingest(key, peak) {
        if (!Number.isFinite(peak)) return;
        samples.set(key, Date.now());
        hasSamples = true;
        const level = peak > floorDb ? "sound" : "floor";
        if (levels[key] !== level) levels = Object.assign({}, levels, { [key]: level });
    }
    function expire() {
        const cutoff = Date.now() - freshnessMs;
        let next = null;
        for (const [key, time] of samples) {
            if (time > cutoff) continue;
            samples.delete(key);
            if (!next) next = Object.assign({}, levels);
            delete next[key];
        }
        if (next) levels = next;
        hasSamples = samples.size > 0;
    }
    function levelFor(cell, wire) {
        if (!active) return "unknown";
        if (cell.stage === "input") return levels["src/" + cell.g.id] || "unknown";
        if (wire || cell.stage !== "writer") return "unknown";
        const left = levels[cell.g.id + "/left"], right = levels[cell.g.id + "/right"];
        if (left === "sound" || right === "sound") return "sound";
        return left === "floor" && right === "floor" ? "floor" : "unknown";
    }
    function description(level) {
        if (level === "sound") return qsTr("Signal détecté");
        if (level === "floor") return qsTr("Au plancher de mesure (−120 dBFS)");
        return qsTr("Niveau non mesuré ou relevé périmé");
    }
    onActiveChanged: if (!active) clear()
    onClientChanged: clear()

    property Connections listener: Connections {
        target: meter.active ? meter.client : null
        function onEventReceived(type, data) {
            if (type === "sourceMeter" && typeof data?.sourceId === "string")
                meter.ingest("src/" + data.sourceId, data.peakDb);
            else if (type === "outputMeter" && ["master","cue"].includes(data?.output) && ["left","right"].includes(data.channel))
                meter.ingest(data.output + "/" + data.channel, data.peakDb);
        }
    }
    property Timer expiry: Timer {
        interval: 100; repeat: true; running: meter.active && meter.hasSamples
        onTriggered: meter.expire()
    }
}
