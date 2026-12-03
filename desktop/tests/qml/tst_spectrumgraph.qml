import QtQuick
import QtTest
import "../../qml/graphs"
import "../../qml/panels"

Item {
    id: root
    width: 640
    height: 300

    Component {
        id: graphComponent
        SpectrumGraph {
            width: 640
            height: 300
            bandsHz: [20, 100, 1000, 10000, 20000]
            series: [
                { values: [-72, -60, -42, -30, -24], color: "#5cd3ff" },
                { values: [-84, -66, -48, -36, -30], color: "#f2a65a" }
            ]
            markerHz: 250
            markerLabel: qsTr("Side HPF 250 Hz")
        }
    }

    TestCase {
        name: "SpectrumGraph"
        when: windowShown

        Component { id: axisFactory; FrequencyAxis { left: 0; right: 140 } }
        function test_graduationsSelonLargeur() {
            const axis = createTemporaryObject(axisFactory, root)
            const narrow = axis.labels.slice().sort((a,b) => a.start-b.start)
            for (const hz of [20, 1000, 20000]) verify(narrow.some(t => t.hz === hz))
            for (let i=1; i<narrow.length; i++) verify(narrow[i-1].end < narrow[i].start)
            axis.right = 600
            verify(axis.labels.length > narrow.length)
            compare(axis.labels.length, axis.ticks.length)
        }

        Component {
            id: analyzerFactory
            AnalyzerPanel {
                width: 335
                connected: true
                store: QtObject {
                    property var engine: ({status:"running"})
                    property var master: ({})
                }
                resource: QtObject {
                    property var calls: []
                    property var state: ({state:"stopped"})
                    property var spectrum: ({})
                    property bool pending: false
                    property string error: ""
                    signal started()
                    function start() { calls.push("start"); pending = true }
                    function stop() { calls.push("stop"); pending = true }
                    function dismissError() { error = "" }
                }
            }
        }
        function test_acquisitionIndependanteDuRepli() {
            const panel = createTemporaryObject(analyzerFactory, root)
            const disclosure = findChild(panel, "ana-toggle")
            const acquire = findChild(panel, "ana-acquisition")
            disclosure.clicked()
            compare(panel.expanded, true)
            compare(panel.resource.calls.length, 0)
            acquire.clicked()
            verify(!panel.running && panel.commandPending)
            panel.resource.state = {state:"running"}
            panel.resource.pending = false
            panel.resource.started()
            disclosure.clicked()
            verify(panel.running && !panel.expanded && acquire.enabled)
            compare(panel.resource.calls.length, 1)
            acquire.clicked()
            compare(panel.resource.calls[1], "stop")
            panel.resource.pending = false
            panel.resource.error = "Échec de l’arrêt"
            verify(acquire.enabled && panel.running)
            compare(panel.errorText, "Échec de l’arrêt")
        }

        function test_logFrequencyAndDecibelAxes() {
            let graph = createTemporaryObject(graphComponent, root)
            verify(!!graph, "Component exists")
            compare(graph.xOf(20), 42)
            compare(graph.xOf(20000), 628)
            compare(graph.yOf(0), 8)
            compare(graph.yOf(-96), 274)
        }

        function test_curvesCanBeRenderedToImage() {
            let graph = createTemporaryObject(graphComponent, root)
            verify(!!graph, "Component exists")
            let result = null
            verify(graph.grabToImage(function (image) { result = image }))
            tryVerify(function () { return result !== null })
            compare(result.saveToFile(testSpectrumCapture), true)
        }
    }
}
