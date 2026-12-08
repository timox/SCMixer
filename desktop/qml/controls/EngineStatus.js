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
