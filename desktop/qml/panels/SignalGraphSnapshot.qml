import QtQuick

// Read-only projections of the same SC server. Either endpoint can remain usable when the other fails.
QtObject {
    id: snapshot
    required property var store
    required property bool running
    required property var nodeTree
    readonly property var tree: running && nodeTree?.snapshot?.nodes ? nodeTree.snapshot : null
    required property var routing
    readonly property var groups: running && routing?.snapshot?.groups || []
    readonly property var links: running && routing?.snapshot?.connections || []
    readonly property string treeStatus: running ? nodeTree?.error || "" : ""
    readonly property string routingStatus: running ? routing?.error || "" : ""
    property bool ready: false

    function reload() {
        if (!running) return;
        nodeTree?.refresh();
        routing?.refresh();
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
        }
    }
    readonly property Timer refreshTimer: Timer {
        interval: 120
        onTriggered: snapshot.reload()
    }
    readonly property Connections stateEvents: Connections {
        target: snapshot.store
        function onEngineChanged() {
            if (snapshot.running && !snapshot.refreshTimer.running)
                snapshot.refreshTimer.start();
        }
    }
}
