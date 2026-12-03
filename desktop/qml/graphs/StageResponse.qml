import QtQml

QtObject {
    id: response
    required property var target
    required property string stage
    required property int count
    required property var settings
    property bool wholeChain: false
    property bool active: true
    readonly property bool connected: target?.connected ?? false
    property var rows: []
    property string error: ""
    property int revision: 0

    function invalidate() {
        ++revision
        rows = []
        error = ""
        Qt.callLater(load)
    }
    function load() {
        if (!active || !connected || (!stage && !wholeChain) || !settings) return
        const current = revision
        target.readCurve(stage, count, response, function(points, message) {
            if (current === revision) {
                rows = points
                error = message
            }
        })
    }
    onTargetChanged: invalidate()
    onWholeChainChanged: invalidate()
    onStageChanged: invalidate()
    onCountChanged: invalidate()
    onSettingsChanged: invalidate()
    onConnectedChanged: invalidate()
    onActiveChanged: invalidate()
}
