import QtQuick
import QtTest
import "../../qml/controls"
import "../../qml/controls/CompiledGraphLayout.js" as Graph

Item {
    width: 900; height: 600
    QtObject {
        id: resource
        property var document: ({synthDef:"mx_test", nodes:[
            {id:0,index:0,className:"Control",calculationRate:"kr",outputs:2,inputs:[]},
            {id:1,index:1,className:"In",calculationRate:"ar",outputs:1,inputs:[]},
            {id:2,index:2,className:"HPF",calculationRate:"ar",outputs:1,inputs:[{argument:"in",node:1,output:0},{argument:"freq",node:0,output:1}]},
            {id:3,index:3,className:"BinaryOpUGen",operator:"*",calculationRate:"ar",outputs:1,inputs:[{node:2,output:0},{value:0.5}]},
            {id:4,index:4,className:"Out",calculationRate:"ar",outputs:0,inputs:[{node:3,output:0}]}],
            controls:[{node:0,output:1,name:"freq",default:100,setting:{field:"hz"}}],
            stages:[{scope:"output",stage:"hp",nodeIndices:[2]}]})
        function graph(name, owner) { return resource }
        function refresh() {}
    }
    DspGraph { id: graph; anchors.fill: parent; library: resource; synthDef: "mx_test"; stageName: "hp"; scope:"output" }
    TestCase {
        name: "GrapheUGens"
        when: windowShown
        function test_compiledPortsAndSelection() {
            const map = findChild(graph, "ugen-map")
            tryVerify(() => graph.selected !== null)
            compare(map.plan.nodes.map(n => n.id), [0,1,2,3])
            const edge = map.plan.edges.find(e => e.to === 2 && e.slot === 1)
            compare([edge.from,edge.output,edge.rate], [0,1,"kr"])
            verify(edge.y1 < edge.y2)
            compare(graph.selected.id, 2)
            const inputLink = findChild(map, "ugen-edge-0-2-1")
            verify(inputLink.highlighted)
            compare(map.plan.nodes[0].controls[0].setting.field, "hz")
            compare(map.plan.nodes[3].label, "3_×")
            compare(map.plan.nodes[3].inputs[1].value, 0.5)
            const previousWidth = map.plan.width
            map.zoomAt(map.zoom / 1.3, map.width / 2, map.height / 2)
            verify(map.plan.width < previousWidth)
            graph.choose(3)
            verify(!findChild(map, "ugen-edge-0-2-1").highlighted)
            verify(findChild(map, "ugen-edge-2-3-0").highlighted)
            verify(graph.describe(graph.selected).includes("4_Out"))
            findChild(graph, "ugen-entire").clicked()
            compare(map.plan.nodes.length, 5)
            compare(map.plan.zones.length, 1)
            graph.stageName = "unknown"
            verify(!findChild(graph, "ugen-stage").enabled)
            verify(findChild(graph, "ugen-status").text.includes("séparément"))
            graph.engineStatus = "stopped"
            verify(!map.visible)
            verify(findChild(graph, "ugen-status").text.includes("quand le moteur tourne"))
        }
    }
}
