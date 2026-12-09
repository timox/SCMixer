import QtQuick
import QtTest
import "../../qml/panels"

Item {
    width: 355; height: 800
    QtObject {
        id: api
        property var request
        property var answer
        function measureSpectrum(selection, owner, callback) { request = selection; answer = callback }
    }
    StageSpectrumProbe {
        id: probe
        width: parent.width
        revision: "sample"
        node: ({id:"eq",nodeId:32,reads:[{first:8,width:2}],writes:[{first:10,width:2}]})
        resource: api
    }
    TestCase {
        name: "StageSpectrum"
        when: windowShown
        function test_measureFreezeAndMove() {
            const start = findChild(probe,"probe-start")
            verify(!api.request)
            mouseClick(start)
            compare(api.request.input,8)
            compare(api.request.output,10)
            const frame = {capturedAt:"2026-12-04T18:12:34Z",binHz:100,before:[-60,-40,-60],after:[-60,-25,-60],
                           rise:{hz:200,afterDb:-25,deltaDb:15}}
            const first = api.answer
            first(frame, "")
            compare(probe.history.length,1)
            waitForRendering(probe)
            tryVerify(()=>api.answer !== first)
            const previous = api.answer
            mouseClick(start)
            verify(!probe.acquiring)
            compare(probe.history.length,1)
            probe.node = {id:"insert",nodeId:45,reads:[{first:9,width:1}],writes:[{first:20,width:1}]}
            compare(probe.history.length,0)
            mouseClick(start)
            compare(api.request.id,"eq")
            previous(frame,"")
            compare(probe.history.length,0)
            compare(api.request.id,"insert")
            compare(api.request.input,9)
            api.answer(null,"Relevé périmé")
            verify(!probe.acquiring)
            compare(probe.error,"Relevé périmé")
        }
    }
}
