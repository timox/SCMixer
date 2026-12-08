import QtQuick
import QtQuick.Controls
import QtTest
import "../../qml/tabs"
import "../../qml/controls"
import SCMixer.Theme
import "CompiledOutput.js" as Compiled

TestCase {
    name: "CaptureGrapheCompile"
    when: windowShown
    ApplicationWindow {
        id: window
        width: 1280; height: 800
        visible: true; color: Theme.bgPanel; palette: MixerPalette {}
        DspDictionaryTab {
            id: dictionary
            anchors.fill: parent
            parameters: parametersFixture
            dspLibrary: QtObject {
                function graph(name, owner) { return {document: Compiled.graph, refresh() {}} }
                function help(name, owner) { return {document:{title:name}, refresh() {}} }
            }
        }
    }
    function test_vue() {
        dictionary.selectedKey = dictionary.rows.find(r => r.scope === "output" && r.stage === "sideHpf").key
        const tab = findChild(dictionary, "dsp-graph-tab")
        waitForPolish(tab.parent)
        waitForRendering(dictionary)
        mouseClick(tab)
        const map = findChild(dictionary, "ugen-map")
        tryVerify(() => map?.plan.nodes.some(n => n.inStage && n.raw.className === "HPF"))
        const filter = map.plan.nodes.find(n => n.inStage && n.raw.className === "HPF")
        const graph = map.parent
        findChild(graph, "ugen-entire").clicked()
        tryCompare(map.plan.nodes, "length", Compiled.graph.nodes.length)
        verify(map.plan.zones.some(zone => zone.stage === "eq"))
        findChild(graph, "ugen-stage").clicked()
        tryVerify(() => map.plan.nodes.length < Compiled.graph.nodes.length)
        waitForPolish(map)
        waitForRendering(map)
        graph.choose(filter.id)
        compare(graph.selected.id, filter.id)
        waitForRendering(map)
        const path = Qt.resolvedUrl("fiche-graphe-compile.png").toString()
        grabImage(window.contentItem).save(decodeURIComponent(path.slice(Qt.platform.os === "windows" ? 8 : 7)))
        const code = findChild(graph, "ugen-open-code")
        verify(code.visible)
        mouseClick(code)
        const listing = findChild(dictionary, "dsp-source-code")
        tryVerify(() => listing.visible && listing.highlight.from === filter.raw.sourceRange.from)
        mouseClick(tab)
        const reopened = findChild(dictionary, "ugen-map").parent
        reopened.choose(filter.id)
        const help = findChild(reopened, "ugen-open-help")
        verify(help.visible)
        waitForPolish(help.parent)
        mouseClick(help)
        tryVerify(() => findChild(dictionary, "schelp-article")?.document?.title === "HPF")
    }
}
