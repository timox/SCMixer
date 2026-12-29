import QtQuick
import QtTest
import "../../qml/panels"
import "../../qml/panels/LanePresentation.js" as Presentation

Item {
    width: 650
    height: 500
    QtObject {
        id: backend
        property var lanes: [{name:"Master", kind:"output", id:"master"}]
        property bool editable: true
        property var limits: ({minDestinations:0})
        property var dspLibrary: null
        property var sent: []
        function setDestinations(lane, draft, flag) { sent.push(draft); }
    }
    LaneDestinations {
        id: dialog
        lane: ({kind:"bus", name:"Batterie", revision:1, width:2, destinations:[],
                destinationTargets:[{kind:"lane", laneId:"master", width:2, levelDb:0, mute:false}]})
        controller: backend
    }
    TestCase {
        name: "LaneDestinations"
        when: windowShown
        function test_removedLane() {
            const lanes = [{name: "aaa", kind: "bus", id: "new"}]
            compare(Presentation.destinationName({kind: "lane", laneId: "new"}, lanes), "aaa")
            compare(Presentation.destinationName({kind: "lane", laneId: "d044f4f5"}, lanes), "Couloir retiré")
        }
        function test_lastDestination() {
            const before = dialog.lane
            dialog.lane = Object.assign({}, before, {destinations: [{kind:"lane", laneId:"master", levelDb:0,
                mute:false, channelMap:[{from:1,to:1},{from:2,to:2}]}]})
            const count = backend.sent.length
            dialog.open()
            tryCompare(dialog, "opened", true)
            const target = findChild(dialog.contentItem, "lane-dest-lane/master")
            verify(target.enabled)
            mouseClick(target)
            const apply = findChild(dialog.footer, "lane-save-destinations")
            verify(apply.enabled)
            mouseClick(apply)
            compare(backend.sent.length, count + 1)
            compare(backend.sent[count], [])
            dialog.lane = before
        }
        function test_channelKeyboard() {
            backend.sent = []
            dialog.open()
            tryCompare(dialog, "opened", true)
            const target = findChild(dialog.contentItem, "lane-dest-lane/master")
            mouseClick(target)
            const field = findChild(dialog.contentItem, "lane-map-lane/master")
            const apply = findChild(dialog.footer, "lane-save-destinations")
            compare(field.text, "1:1, 2:2")
            verify(apply.enabled)
            field.forceActiveFocus()
            for (const input of ["1->3", "1->2, 1->2", "1:2, 2:1"]) {
                field.selectAll()
                for (const ch of input) keyClick(ch)
                compare(field.text, input)
                verify(field.activeFocus)
                verify(field.hint.includes(input === "1->3" ? "Master · canal 3" : input === "1->2, 1->2" ? "1:2 répétée" : "1 vers 2"))
                compare(apply.enabled, input === "1:2, 2:1")
            }
            compare(backend.sent.length, 0)
            mouseClick(apply)
            compare(backend.sent.length, 1)
            compare(backend.sent[0][0].channelMap, [{from:1,to:2},{from:2,to:1}])
        }
    }
}
