import QtQuick
import QtTest
import QtQuick.Controls
import "../../qml/controls"
import SCMixer.Theme
import "../../qml/dsp"
import "Exemples.js" as Exemples

Item {
    ApplicationWindow {
        id: window
        palette: MixerPalette {}
        visible: true
        width: 900
        height: 640
        Rectangle {
            id: screen
            width: 900
            height: 640
            color: Theme.panel
            QtObject {
                id: library
                function graph(name, owner) { return {document: Exemples.graph, error: "", loading:false, refresh:() => {}} }
                function helpUrl(name) { return "http://127.0.0.1:3100/api/supercollider/help/" + name }
                function help(name, owner) { return {document: name === "SOS" ? Exemples.help : {}, error:"", loading:false, refresh:() => {}} }
                function variants(scope, stage, owner) { return variantsFixture }
            }
            QtObject {
                id: variantsFixture
                property bool connected: true
                property bool pending: false
                property var entries: {
                    const template = Exemples.native.find(item => item.model === "BHiPass4")
                    return Exemples.native.concat([Object.assign({}, template, {
                        native:false, id:"variant-demo", name:"Passe-haut de démonstration",
                        note:"Variante de démonstration pour la revue graphique.", formula:template.formula + " * 0.8"
                    })])
                }
                signal completed(string action, var entry)
                signal failed(string message)
                function refresh() { Qt.callLater(() => completed("list", {})) }
            }
            DspSheetView {
                id: sheet
                anchors.fill: parent
                anchors.margins: Theme.graphFramePadding
                stage: "smoothing"
                descriptors: parametersFixture.source.smoothing
                dspLibrary: library
                store: testStore
                context: ({width: 2, targetLabel: "Source de test"})
                dspTarget: ({scope:"source", targetId:"src-1"})
                notesLocation: testDspNotesLocation
            }
            TestCase {
                name: "DspSheetCaptures"
                when: windowShown
                function capture(file) {
                    waitForPolish(screen)
                    waitForRendering(screen)
                    const raster = grabImage(screen)
                    const path = Qt.resolvedUrl(file).toString()
                    raster.save(decodeURIComponent(path.slice(Qt.platform.os === "windows" ? 8 : 7)))
                }
                function test_capture() {
                    testBridge.applyState(stateFixture)
                    verify(!!findChild(screen, "dsp-signature-SOS.ar"))
                    capture("fiche-parametres.png")
                    mouseClick(findChild(screen, "dsp-code-tab"))
                    tryVerify(() => findChild(screen, "dsp-source-code").visible)
                    capture("fiche-code.png")
                    mouseClick(findChild(screen, "dsp-help-tab"))
                    mouseClick(findChild(screen, "doc-SOS"))
                    tryVerify(() => !!findChild(screen, "schelp-article")?.document?.examples?.length)
                    capture("fiche-aide.png")
                    mouseClick(findChild(screen, "dsp-graph-tab"))
                    tryVerify(() => findChild(screen, "ugen-picker")?.count > 0)
                    capture("fiche-graphe-actuel.png")
                    sheet.stage = "hp"
                    sheet.descriptors = parametersFixture.source.hp
                    sheet.value = {model:"BHiPass4"}
                    const variantsTab = findChild(screen, "dsp-variants-tab")
                    tryVerify(() => variantsTab.visible && variantsTab.width > 0)
                    waitForPolish(variantsTab.parent)
                    waitForRendering(screen)
                    mouseClick(variantsTab)
                    tryCompare(variantsTab, "checked", true)
                    const picker = findChild(screen, "dsp-variant-picker")
                    tryVerify(() => picker && picker.count === 5 && picker.itemAt(2).checked)
                    capture("fiche-traitement-origine.png")
                    picker.itemAt(4).clicked()
                    tryVerify(() => picker.itemAt(4).checked)
                    capture("fiche-variantes.png")

                }
            }
    }
    }
}
