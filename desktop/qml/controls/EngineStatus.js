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

// État TimoxVasio lu dans l'état moteur publié ; tone suit les tons de Badge (ok, bypass, mute, neutral).
function timox(connected, engine) {
    const status = engine.status || "stopped"
    const pid = engine.scsynthPid ? " · PID " + engine.scsynthPid : ""
    if (engine.audioBackend === "wasapi") return {text: (engine.audioSelection?.outputName || "WASAPI") + " · " + (engine.audioSelection?.mode === "exclusive" ? qsTr("Exclusif") : qsTr("Partagé")) + " · " + (connected ? label(status) : qsTr("API indisponible")), tone: !connected || status === "failed" ? "mute" : status === "running" ? "ok" : "neutral"}
    if (engine.audioBackend === "asio") return {text: "ASIO · " + engine.audioSelection.driver + " · " + (connected ? label(status) : qsTr("API indisponible")), tone: !connected || status === "failed" ? "mute" : status === "running" ? "ok" : "neutral"}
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
