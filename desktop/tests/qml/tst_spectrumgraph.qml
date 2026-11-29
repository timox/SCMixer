import QtQuick
import QtTest
import "../../qml/graphs"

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
            compare(result.saveToFile(Qt.resolvedUrl("../../build/release/spectrumgraph-visual-check.png").toString()), true)
        }
    }
}
