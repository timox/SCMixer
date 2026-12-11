import QtQuick

// Read-only projections of the same SC server. Either endpoint can remain usable when the other fails.
QtObject {
    id: snapshot
    required property var client
    required property bool running
    property var tree: null
    property var groups: []
    property var links: []
    property string treeStatus: ""
    property string routingStatus: ""
    readonly property string treePath: "/api/engine/node-tree"
    readonly property string routingPath: "/api/signal-graph"
    property bool readingTree: false
    property bool readingRoutes: false
    property bool treePending: false
    property bool routesPending: false
    property bool ready: false

    function reload() {
        if (!running || !client) return;
        if (readingTree) treePending = true;
        else { readingTree = true; client.getLatest(treePath) }
        if (readingRoutes) routesPending = true;
        else { readingRoutes = true; client.getLatest(routingPath) }
    }
    function finish(path) {
        if (path === treePath) {
            readingTree = treePending;
            treePending = false;
            if (readingTree) client.getLatest(path);
        } else {
            readingRoutes = routesPending;
            routesPending = false;
            if (readingRoutes) client.getLatest(path);
        }
    }
    function accept(path, body, error) {
        if (!running || (path !== treePath && path !== routingPath)) return;
        if (path === treePath) {
            const valid = Number.isInteger(body?.rootId) && Number.isInteger(body.nodes?.length);
            treeStatus = valid ? "" : error || qsTr("Arbre indisponible");
            const next = valid ? body : null;
            if (JSON.stringify(tree) !== JSON.stringify(next)) tree = next;
        } else {
            const valid = body?.status === "running" && Number.isInteger(body.groups?.length);
            const next = valid ? Array.from(body.groups) : [];
            const connections = valid ? Array.from(body.connections || []) : [];
            routingStatus = valid ? (next.length ? "" : qsTr("Aucun groupe confirmé.")) : error || qsTr("Routage indisponible");
            if (JSON.stringify(groups) !== JSON.stringify(next)) groups = next;
            if (JSON.stringify(links) !== JSON.stringify(connections)) links = connections;
        }
        finish(path);
    }
    Component.onCompleted: {
        ready = true;
        if (running) reload();
    }
    onRunningChanged: {
        if (running) {
            if (ready) reload();
        } else {
            refreshTimer.stop();
            readingTree = readingRoutes = treePending = routesPending = false;
            tree = null;
            groups = [];
            links = [];
            treeStatus = routingStatus = "";
        }
    }
    readonly property Timer refreshTimer: Timer {
        interval: 120
        onTriggered: snapshot.reload()
    }
    readonly property Connections apiEvents: Connections {
        target: snapshot.client
        function onEventReceived(type, data) {
            if (type === "stateChanged" && snapshot.running && !snapshot.refreshTimer.running)
                snapshot.refreshTimer.start();
        }
        function onResponseReceived(method, path, body) {
            if (method === "GET") snapshot.accept(path, body, "");
        }
        function onRequestFailed(method, path, code, message) {
            if (method === "GET") snapshot.accept(path, null, message);
        }
    }
}
