import QtQuick
// Ressources de démonstration : mêmes signatures que ProcessingResources, servies par le moteur simulé.
QtObject {
    id: res
    property string base: ""
    property var client: null
    function http(method, path, body, done) {
        const x = new XMLHttpRequest()
        x.onreadystatechange = function() {
            if (x.readyState !== XMLHttpRequest.DONE) return
            let data = null
            try { data = x.responseText ? JSON.parse(x.responseText) : null } catch (e) {}
            const ok = x.status >= 200 && x.status < 300
            done(ok ? data : null, ok ? "" : (data?.error?.message || ("HTTP " + x.status)), ok ? "" : (data?.error?.code || ""))
        }
        x.open(method, base + path)
        x.setRequestHeader("content-type", "application/json")
        x.send(body === undefined ? null : JSON.stringify(body))
    }
    function announce(body) {
        const lane = body?.lane
        if (lane && client) Qt.callLater(() => client.eventReceived("lanes.changed", {laneId: lane.id, revision: lane.revision}))
    }
    function readLanes(owner, done) { http("GET", "/api/lanes", undefined, (d, e) => done(d, e)) }
    function readLane(id, owner, done) { http("GET", "/api/lanes/" + id, undefined, (d, e, c) => done(d, e, c)) }
    function readLaneLimits(owner, done) { http("GET", "/api/lanes/limits", undefined, (d, e) => done(d, e)) }
    function setLaneSpectrum(ids, owner, done) { done({bandsHz: []}, "") }
    function mut(method, path, body, done) { http(method, path, body, (d, e) => { done(d, e); if (!e) announce(d) }) }
    function editLaneStep(lane, step, edit, revision, owner, done) { mut("PATCH", "/api/lanes/" + lane + "/steps/" + step, Object.assign({revision}, edit), done) }
    function insertLaneStep(lane, ins, revision, owner, done) { mut("POST", "/api/lanes/" + lane + "/steps", Object.assign({revision}, ins), done) }
    function removeLaneStep(lane, step, revision, owner, done) { mut("DELETE", "/api/lanes/" + lane + "/steps/" + step + "?revision=" + revision, undefined, done) }
    function editLaneCut(lane, step, add, hz, revision, owner, done) { mut(add ? "POST" : "DELETE", "/api/lanes/" + lane + "/steps/" + step + "/cuts", {hz, revision}, done) }
    function undoLane(lane, token, revision, owner, done) { mut("POST", "/api/lanes/" + lane + "/undo", {token, revision}, done) }
    function monitorLane(lane, fields, revision, owner, done) { mut("PATCH", "/api/lanes/" + lane + "/monitor", Object.assign({revision}, fields), done) }
    function createBus(name, width, destinations, owner, done) { mut("POST", "/api/lanes", {name, width, destinations}, done) }
    function removeBus(lane, revision, owner, done) { mut("DELETE", "/api/lanes/" + lane + "?revision=" + revision, undefined, done) }
    function setDestinations(lane, destinations, revision, owner, done) { mut("PUT", "/api/lanes/" + lane + "/destinations", {destinations, revision}, done) }
    function moveStep(lane, step, after, revision, owner, done) { mut("PATCH", "/api/lanes/" + lane + "/steps/" + step, {after, revision}, done) }
}
