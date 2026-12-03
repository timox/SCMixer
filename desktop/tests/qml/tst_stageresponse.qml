import QtQuick
import QtTest
import "../../qml/graphs"

TestCase {
    name: "StageResponse"
    QtObject {
        id: target
        property bool connected: true
        property var pending: []
        function readCurve(stage, count, owner, done) {
            pending = pending.concat([{stage: stage, done: done}])
        }
    }
    Component {
        id: reader
        StageResponse { target: null; stage: "eq"; count: 160; settings: ({}) }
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
