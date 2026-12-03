import QtQuick
import QtTest
import "../../qml/panels"

Item {
    GraphToolbox { id: tools; width: 280 }
    TestCase {
        name: "GraphTools"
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
