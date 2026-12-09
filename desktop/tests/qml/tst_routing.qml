import QtQuick
import QtTest
import "../../qml/tabs"

RoutingTab {
    id: routing
    width: 800
    height: 500
    store: testStore
    physical: QtObject {
        id: physicalFake
        property var pairs: [{ endpointId: "physical:rme:output:1", name: "Out 1 / Out 2", channels: [1, 2] },
                             { endpointId: "physical:rme:output:3", name: "Out 3 / Out 4", channels: [3, 4] }]
        property string driverName: "RME"
        property string error: ""
        property var chosen: []
        function refresh() {}
        function choose(output, endpointId) { chosen = chosen.concat([[output, endpointId]]); }
    }

    TestCase {
        name: "Routage"
        when: windowShown

        function test_physicalPairChoice() {
            var master = findChild(routing, "destination-master");
            verify(master !== null);
            compare(master.currentText, "Aucune");
            compare(master.count, 3);
            master.activated(2);
            compare(physicalFake.chosen, [["master", "physical:rme:output:3"]]);
        }

        function test_sourceChannelsExpandIndependently() {
            testBridge.reset();
            var first = stateFixture.sources[0];
            var second = stateFixture.sources[1];
            var header = findChild(routing, "route-inputs-" + second.id);
            verify(header !== null);
            var channel = "route-channel-" + second.firstChannel;
            compare(findChild(routing, channel), null);
            mouseClick(header);
            tryVerify(function () { return findChild(routing, channel) !== null; });
            compare(findChild(routing, "route-channel-" + first.firstChannel), null);
            mouseClick(header);
            tryCompare(header, "expanded", false);
            compare(findChild(routing, channel), null);
        }
    }
}
