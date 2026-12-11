import QtQuick
import QtTest
import "../../qml/panels"

Item {
    width: 900
    height: 480
    QtObject {
        id: api
        signal eventReceived(string type, var data)
    }
    SignalRoutingMap {
        id: map
        anchors.fill: parent
        client: api
        running: true
        groups: [
            {id:"src", groupId:10, label:"Source", lanes:[{id:"4", width:2, label:"Bus source", nodes:[
                {id:"1", stage:"input", label:"Entrée", synthDef:"mx_in_2"},
                {id:"3", stage:"mix", label:"Mix", synthDef:"mx_mix_2"}
            ]}]},
            {id:"master", groupId:11, label:"Master", lanes:[{id:"8", width:2, label:"Somme", nodes:[
                {id:"5", stage:"writer", label:"Sortie", synthDef:"mx_output_writer"}
            ]}]}
        ]
        links: [{from:"1", to:"3", busId:"4"}, {from:"3", to:"5", busId:"8"}]
    }
    TestCase {
        name: "GraphActivity"
        when: windowShown
        function test_dragMovesBlockAndCable() {
            const tile = findChild(map, "route-port-src")
            const wire = findChild(map, "route-src-master")
            verify(wire.x2 - wire.x1 > 250)
            const x = tile.x, y = tile.y
            const start = tile.mapToItem(map, 30, 20)
            mouseDrag(map, start.x, start.y, 72, 48, Qt.LeftButton)
            tryVerify(() => tile.x > x + 40 && tile.y > y + 20)
            compare(wire.x1, tile.x + tile.width)
            compare(wire.y1, tile.y + tile.height / 2)
            const arrange = findChild(map, "route-arrange")
            tryVerify(() => arrange.visible && arrange.width > 0)
            waitForRendering(arrange)
            mouseClick(arrange)
            tryCompare(tile, "x", x)
            compare(tile.y, y)
        }
        function test_onlyMeasuredSegmentsCarrySound() {
            mouseClick(findChild(map, "route-active-circuits"));
            api.eventReceived("sourceMeter", {sourceId:"src", peakDb:-12});
            compare(findChild(map, "route-src-master").level, "unknown");
            map.selectionId = "10";
            map.selectionKind = "group";
            tryVerify(() => !!findChild(map, "route-1-3"));
            const edge = findChild(map, "route-1-3");
            tryCompare(edge, "level", "sound");
            api.eventReceived("sourceMeter", {sourceId:"src", peakDb:-120});
            tryCompare(edge, "level", "floor");
            tryCompare(edge, "level", "unknown", 2000);
            map.selectionId = "11";
            tryVerify(() => !!findChild(map, "route-port-5"));
            const output = findChild(map, "route-port-5");
            api.eventReceived("outputMeter", {output:"master", channel:"left", peakDb:-120});
            compare(output.level, "unknown");
            api.eventReceived("outputMeter", {output:"master", channel:"right", peakDb:-120});
            compare(output.level, "floor");
            api.eventReceived("outputMeter", {output:"master", channel:"right", peakDb:-6});
            compare(output.level, "sound");
            compare(findChild(map, "route-src-5").level, "unknown");
            map.visible = false;
            compare(output.level, "unknown");
        }
    }
}
