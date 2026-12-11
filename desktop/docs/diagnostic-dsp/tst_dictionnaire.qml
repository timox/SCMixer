import QtQuick
import QtQuick.Controls
import QtTest
import "../../qml/tabs"
import "../../qml/controls"
import SCMixer.Theme
import "Exemples.js" as Exemples

TestCase {
    name: "DictionnaireCaptures"
    when: windowShown

    ApplicationWindow {
        id: window
        width: 1280
        height: 800
        visible: true
        color: Theme.bgPanel
        palette: MixerPalette {}
        DspDictionaryTab {
            id: dictionary
            anchors.fill: parent
            parameters: parametersFixture
            store: testStore
            dspLibrary: library
        }
    }
    QtObject {
        id: library
        function variants(scope, stage, owner) { return variantCatalog }
        function helpUrl(name) { return "http://127.0.0.1:3100/api/supercollider/help/" + name }
        function help(name, owner) {
            return {document: name === "HPF" ? Exemples.highPassHelp : ({}), refresh() {}}
        }
    }

    QtObject {
        id: variantCatalog
        property bool connected: true
        property bool pending: false
        readonly property var original: Exemples.native.find(entry => entry.model === "HPF")
        readonly property var copy: Object.assign({}, original, {
            id:"variante-capture", native:false, name:"Passe-haut atténué",
            note:"Atténuation après le filtre de la source.", formula:"(" + original.formula + ") * 0.8"
        })
        readonly property var entries: [original, copy, Object.assign({}, copy, {id:"variante-essai", name:"Passe-haut essai"})]
        signal completed(string action, var result)
        signal failed(string message)
        function refresh() { Qt.callLater(() => completed("list", {})) }
    }

    function test_variantes() {
        const state = JSON.parse(JSON.stringify(stateFixture))
        state.sources[0].name = "VLC"
        state.sources[0].displayName = "VLC"
        state.sources[0].variants = {hp:Object.assign({}, variantCatalog.copy, {formula:variantCatalog.original.formula})}
        testBridge.applyState(state)
        dictionary.selectedKey = dictionary.rows.find(row => row.scope === "source" && row.stage === "hp").key
        const tab = findChild(dictionary, "dsp-variants-tab")
        tryVerify(() => tab.visible && tab.width > 0)
        waitForPolish(tab.parent)
        waitForRendering(dictionary)
        mouseClick(tab)
        tryVerify(() => findChild(dictionary, "dsp-variant-picker")?.count === 3)
        const list = findChild(dictionary, "dsp-variant-picker")
        list.itemAt(1).clicked()
        const choice = findChild(dictionary, "dsp-variant-target")
        choice.activated(1)
        const apply = findChild(dictionary, "dsp-variant-apply")
        tryVerify(() => apply.enabled && apply.label.includes("VLC"))
        const panel = findChild(dictionary, "dsp-variant-comparison")
        tryVerify(() => panel.opened && !panel.compact)
        save("fiche-variantes.png")
    }

    function save(file) {
        waitForPolish(dictionary)
        waitForRendering(dictionary)
        const path = Qt.resolvedUrl(file).toString()
        grabImage(window.contentItem).save(decodeURIComponent(path.slice(Qt.platform.os === "windows" ? 8 : 7)))
    }
    function test_dictionnaireEtAide() {
        testBridge.applyState(stateFixture)
        const row = dictionary.rows.find(r => r.scope === "output" && r.stage === "sideHpf")
        verify(row)
        dictionary.selectedKey = row.key
        const sheet = findChild(dictionary, "dictionary-sheet")
        tryVerify(() => sheet.stage === "sideHpf")
        sheet.notesLocation = testDspNotesLocation
        const side = findChild(dictionary, "dictionary-context")
        tryVerify(() => side.visible && side.width > 0)
        verify(findChild(side, "dictionary-context-code").visible)
        verify(findChild(side, "dictionary-context-notes").visible)
        const title = findChild(dictionary, "dictionary-stage-title")
        compare(title.font.pixelSize, 22)
        tryVerify(() => !title.truncated, 1500, "Largeur " + title.width + " / " + title.implicitWidth)
        save("dictionnaire-dsp.png")
        mouseClick(findChild(sheet, "dsp-help-tab"))
        mouseClick(findChild(sheet, "doc-HPF"))
        tryVerify(() => findChild(sheet, "schelp-article")?.document?.title === "HPF")
        verify(side.visible)
        save("fiche-aide.png")
    }
}
