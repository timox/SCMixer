import QtQuick
import QtTest
import "../../qml/panels"
import "../../qml/panels/GraphNavigation.js" as Navigation

Item {
    GraphToolbox { id: tools; width: 280 }
    TestCase {
        name: "GraphTools"
        function test_connectedAndUnconnectedPassages() {
            const diagram = {strokes:[
                {role:"trunk",bus:"a",points:[[5,0],[5,10]]},
                {role:"send",bus:"b",points:[[0,3],[8,3]]},
                {role:"send",bus:"c",points:[[0,6],[9,6]]}
            ], pins:[]}
            compare(Navigation.unconnectedPassages(diagram),2)
            diagram.pins.push({bus:"a",x:4.75,y:3.25})
            compare(Navigation.unconnectedPassages(diagram),1)
            diagram.pins.push({bus:"a",x:5,y:6})
            compare(Navigation.unconnectedPassages(diagram),0)
        }
        function test_toolsReportPublishedStateOnly() {
            for (let i=0; i<tools.tabs.length; ++i) {
                tools.currentIndex = i
                tools.resources = {}
                compare(tools.stateLabel, "Pas encore disponible")
                const key = tools.tabs[i].key
                tools.resources = {[key]:{loading:true}}
                compare(tools.stateLabel,"Chargement…")
                tools.resources = {[key]:{error:"lecture interrompue"}}
                compare(tools.stateLabel,"Erreur · lecture interrompue")
            }
        }
    }
}
