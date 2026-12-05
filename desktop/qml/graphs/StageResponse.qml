import QtQml

QtObject {
    id: response
    required property var target
    required property string stage
    required property int count
    required property var settings
    property bool wholeChain: false
    property bool active: true
    property var previewOverrides: null
    readonly property bool connected: target?.connected ?? false
    property var rows: []
    property var markers: []
    property string error: ""
    property int revision: 0
    property double measuredRevision: -1

    readonly property Timer debounce: Timer { interval: 150; onTriggered: response.load() }
    readonly property Connections updates: Connections {
        target: response.wholeChain ? response.target : null
        ignoreUnknownSignals: true
        function onResponseChanged(next) {
            if (next <= response.measuredRevision) return
            response.measuredRevision = next
            response.invalidate()
        }
    }

    function invalidate() {
        ++revision
        rows = []
        markers = []
        error = ""
        if (!active || !connected) return
        if (previewOverrides !== null) debounce.restart()
        else Qt.callLater(load)
    }
    function load() {
        if (!active || !connected || (!stage && !wholeChain) || !settings) return
        const current = revision
        function receive(points, message, marks) {
            if (current !== revision) return
            rows = points || []
            markers = marks || []
            error = message || ""
        }
        if (wholeChain) {
            target.readResponse(count, previewOverrides || {}, response, function(result, message) {
                if (current !== revision || (result?.revision < measuredRevision && !message)) return
                if (Number.isFinite(result?.revision)) measuredRevision = result.revision
                receive(result?.points, message, result?.marks)
            })
        } else if (previewOverrides !== null) {
            target.readCurvePreview(stage, count, previewOverrides, response, receive)
        } else target.readCurve(stage, count, response, receive)
    }
    onTargetChanged: { measuredRevision = -1; invalidate() }
    onWholeChainChanged: invalidate()
    onStageChanged: invalidate()
    onCountChanged: invalidate()
    onSettingsChanged: invalidate()
    onPreviewOverridesChanged: invalidate()
    onConnectedChanged: { measuredRevision = -1; invalidate() }
    onActiveChanged: invalidate()
}
