import QtQuick
import QtTest
import SCMixer.Theme
import "../../qml/panels"

Item {
    width: 900; height: 480
    QtObject {
        id: api
        signal eventReceived(string type, var data)
    }
    GraphActivity {
        id: meter
        client: api; nodes: map.snapshot.nodes; active: map.circuitsActive && map.visible
    }
    SignalRoutingMap {
        id: map
        anchors.fill: parent
        circuitsActive: true
        activity: meter.levels
        snapshot: ({
            groups:[{id:"s",nodeId:0,parent:null,children:["g"]},{id:"g",nodeId:1,parent:"s",children:["a","b","c"]}],
            nodes:[{id:"a",nodeId:5,parent:"g",hints:{instrumented:{event:"sourceMeter",target:"src"}}},
                   {id:"b",nodeId:6,parent:"g",hints:{instrumented:{event:"outputMeter",target:"out"}}},
                   {id:"c",nodeId:7,parent:"g"}],
            buses:[{id:"b1",first:8,width:2,writers:["a","b"],readers:["b","c"]}],
            orphans:[{node:"a",reason:"Port non résolu"}],
            edges:[{from:"a",to:"b",bus:"b1"},{from:"b",to:"c",bus:"b1"}]
        })
    }
    GraphInspector {
        id: inspector
        width: 280; height: parent.height
        anchors.left: parent.right
        snapshot: map.snapshot; modelIndex: map.nav
        selectedId: "s"; trail: [modelIndex.byId.get(selectedId)]
        store: null; dspLibrary: null
    }
    TestCase {
        name: "GraphActivity"
        when: windowShown
        function test_onlyMeasuredSegmentsCarrySound() {
            const [a,b]=map.diagram.strokes
            compare(map.paths.unknown,a.path+b.path)
            api.eventReceived("sourceMeter", {sourceId:"src",peakDb:-12})
            map.selectedId="b1"
            compare(map.paths.sound,a.path)
            verify(findChild(map,"route-signal-rails").z > findChild(map,"route-selection-outline").z)
            verify(findChild(map,"route-signal-a").visible)
            verify(!findChild(map,"route-signal-c").visible)
            map.selectedId=""
            api.eventReceived("sourceMeter", {sourceId:"src",peakDb:-120})
            compare(map.paths.silent,a.path)
            verify(!findChild(map,"route-signal-a").visible)
            tryVerify(()=> !map.paths.silent,2000)
            api.eventReceived("outputMeter", {output:"out",channel:"left",peakDb:-120})
            compare(map.paths.unknown,a.path+b.path)
            api.eventReceived("outputMeter", {output:"out",channel:"right",peakDb:-120})
            compare(map.paths.silent,b.path)
            api.eventReceived("outputMeter", {output:"out",channel:"right",peakDb:-6})
            compare(map.paths.sound,b.path)
            map.visible=false
            compare(map.paths.sound,"")
            map.visible=true
        }
        function test_selectionAndLayers() {
            map.selectedId="b"
            compare(findChild(map,"route-zone-g").color,Theme.selectionZone3)
            compare(findChild(map,"route-zone-s").color,Theme.selectionZone1)
            compare(findChild(map,"route-port-b").z,6)
            compare(findChild(map,"route-tile-b").z,5)
            verify(findChild(map,"route-zone-g").z < findChild(map,"route-frame-g").z)
            map.selectedId="b1"
            compare(map.paths.accent,map.diagram.strokes.map(e=>e.path).join(""))
            verify(findChild(map,"route-tile-a").chosen)
            verify(findChild(map,"route-tile-c").chosen)
            map.selectedId=""
            compare(findChild(map,"route-zone-g").color,"#00000000")
        }
        function test_orphanIsListedButDrawsNoConnection() {
            compare(inspector.orphans.length, 1)
            verify(findChild(inspector, "orphan-a").text.includes("Port non résolu"))
            compare(map.diagram.strokes.length, map.snapshot.edges.length)
            verify(map.diagram.strokes.every(s => s.bus === "b1"))
        }
        function test_fontsAtMinimumZoom() {
            function countLabels(item) {
                if (!item.visible) return 0
                let count = 0
                if (item instanceof Text && item.text) {
                    const origin = item.mapToItem(map, 0, 0)
                    const end = item.mapToItem(map, 0, item.font.pixelSize)
                    verify(end.y - origin.y >= 11, item.text)
                    count++
                }
                for (const child of item.children) count += countLabels(child)
                return count
            }
            try {
                map.zoom = Theme.graphZoomMin
                for (const level of [0,1,2]) {
                    map.detailLevel = level
                    verify(countLabels(map.contentItem) > 0)
                }
            } finally {
                map.zoom = 1
                map.detailLevel = 1
            }
        }
        function test_zoomIsLocalGeometry() {
            const before=JSON.stringify(map.snapshot)
            const width=findChild(map,"route-tile-a").width
            mouseWheel(map,50,50,0,120,Qt.NoButton,Qt.ControlModifier)
            tryVerify(()=>map.zoom>1)
            verify(findChild(map,"route-tile-a").width>width)
            compare(JSON.stringify(map.snapshot),before)
            mouseWheel(map,50,50,0,-120,Qt.NoButton,Qt.ControlModifier)
            tryVerify(()=>Math.abs(map.zoom-1)<0.001)
        }
    }
}
