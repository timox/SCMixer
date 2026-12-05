import QtQuick
import QtTest
import "../../qml/graphs"

TestCase {
    name: "StageResponse"
    QtObject {
        id: target
        property bool connected: true
        property var pending: []
        signal responseChanged(int next)
        function readResponse(count, overrides, owner, done) {
            pending = pending.concat([{overrides, done}])
        }
        function readCurvePreview(stage, count, overrides, owner, done) {
            pending = pending.concat([{stage, overrides, done}])
        }
        function readCurve(stage, count, owner, done) {
            pending = pending.concat([{stage: stage, done: done}])
        }
    }
    Component {
        id: reader
        StageResponse { target: null; stage: "eq"; count: 160; settings: ({}) }
    }
    function test_pendingPreviewUsesLatestOverridesAndDropsStaleMarkers() {
        target.pending = []
        const curve = createTemporaryObject(reader, this, {target, previewOverrides: {eq: {low: 0.2}}})
        curve.previewOverrides = {eq: {low: 0.5}}
        tryVerify(() => target.pending.length === 1)
        compare(target.pending[0].overrides.eq.low, 0.5)
        curve.previewOverrides = {eq: {low: 0.8}}
        target.pending[0].done([{hz: 20}], "", [{key: "low", hz: 41}])
        compare(curve.markers.length, 0)
        tryVerify(() => target.pending.length === 2)
        target.pending[1].done([{hz: 30}], "", [{key: "low", hz: 87}])
        compare(curve.rows[0].hz, 30)
        compare(curve.markers[0].hz, 87)
    }
    function test_measuredChainIgnoresOlderServerRevision() {
        target.pending = []
        const curve = createTemporaryObject(reader, this, {target, wholeChain: true, stage: ""})
        tryVerify(() => target.pending.length === 1)
        target.pending[0].done({revision: 4, points: [{mid: -1}]}, "")
        compare(curve.rows[0].mid, -1)
        target.responseChanged(6)
        tryVerify(() => target.pending.length === 2)
        target.pending[1].done({revision: 5, points: [{mid: -8}]}, "")
        compare(curve.rows.length, 0)
        compare(curve.measuredRevision, 6)
    }
    function test_switchAndHideDiscardLateReads() {
        target.pending = []
        const curve = createTemporaryObject(reader, this, {target: target})
        tryVerify(() => target.pending.length === 1)
        curve.stage = "lp"
        tryVerify(() => target.pending.length === 2)
        compare(target.pending[1].stage, "lp")
        target.pending[1].done([{db: -12}], "")
        target.pending[0].done([{db: 6}], "")
        compare(curve.rows[0].db, -12)
        curve.settings = {freq: 700}
        tryVerify(() => target.pending.length === 3)
        curve.active = false
        target.pending[2].done([{db: 3}], "")
        compare(curve.rows.length, 0)
        curve.active = true
        tryVerify(() => target.pending.length === 4)
        target.connected = false
        target.pending[3].done([{db: 9}], "")
        compare(curve.rows.length, 0)
        target.connected = true
        tryVerify(() => target.pending.length === 5)
        target.pending[4].done([], "Indisponible")
        compare(curve.error, "Indisponible")
        compare(curve.rows.length, 0)
    }
}
