import QtQuick
import QtTest
import "../../qml/tabs"

RoutingTab {
    id: routing
    width: 800
    height: 500
    store: testStore

    TestCase {
        name: "Routage"
        when: windowShown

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
