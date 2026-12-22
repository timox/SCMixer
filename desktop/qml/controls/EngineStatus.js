.pragma library

function label(status) {
    switch (status) {
    case "stopped": return qsTr("arrêté")
    case "starting": return qsTr("démarrage")
    case "waitingTimox": return qsTr("attente TimoxVasio")
    case "restoring": return qsTr("restauration")
    case "running": return qsTr("en marche")
    case "stopping": return qsTr("arrêt en cours")
    case "failed": return qsTr("en échec")
    default: return qsTr("état inconnu")
    }
}

function streamColor(stream) {
    if (stream === "stderr" || stream === "error") return "stateDangerText"
    return stream === "service" ? "accent" : "textPrimary"
}

function timeLabel(value) {
    const instant = new Date(value)
    return Number.isNaN(instant.getTime()) ? "" : Qt.formatTime(instant, "HH:mm:ss.zzz")
}

function insertionUnavailable(status) {
    if (status === "running") return ""
    if (status === "waitingTimox") return qsTr("Le moteur attend TimoxVasio. L’insertion sera possible dès qu’il sera prêt.")
    if (status === "stopped" || status === "failed") return qsTr("Démarrer le moteur pour insérer un effet.")
    return qsTr("Insertion indisponible · moteur %1").arg(label(status))
}

function audioMode(engine) {
    const selection = engine.audioSelection || {}
    if (engine.audioBackend === "wasapi") {
        const mode = selection.mode === "exclusive" ? qsTr("WASAPI direct · Exclusif") : qsTr("WASAPI direct · Partagé")
        return mode + (selection.outputName ? " · " + selection.outputName.replace(/^Windows WASAPI : /, "") : "")
    }
    if (engine.audioBackend === "asio")
        return qsTr("ASIO direct") + (selection.driver ? " · " + selection.driver : "")
    return engine.audioBackend === "pipewire" ? "PipeWire" : "TimoxVasio"
}

// État audio publié par le moteur. Les tons sont ceux du composant Badge.
function audio(connected, engine) {
    const status = engine.status || "stopped"
    const pid = engine.scsynthPid ? " · PID " + engine.scsynthPid : ""
    if (engine.audioBackend === "wasapi" || engine.audioBackend === "asio") {
        return {
            text: audioMode(engine) + " · " + (connected ? label(status) : qsTr("API indisponible")),
            tone: !connected || status === "failed" ? "mute" : status === "running" ? "ok" : "neutral"
        }
    }
    if (engine.audioBackend === "pipewire") {
        if (!connected) return {text: qsTr("PipeWire · API indisponible"), tone: "mute"}
        return {text: "PipeWire · " + label(status) + pid, tone: status === "running" ? "ok" : status === "failed" ? "mute" : "neutral"}
    }
    if (!connected) return {text: "TimoxVasio · API indisponible", tone: "mute"}
    if (status === "waitingTimox") return {text: "TimoxVasio · activation des entrées en attente" + pid, tone: "bypass"}
    if (status === "running") return {text: "TimoxVasio · entrées actives" + pid, tone: "ok"}
    if (status === "failed") return {text: "TimoxVasio · " + (engine.error || "moteur en échec"), tone: "mute"}
    if (status === "stopped") return {text: "TimoxVasio · moteur arrêté", tone: "neutral"}
    return {text: "TimoxVasio · préparation du moteur", tone: "neutral"}
}
