import QtQuick
import QtTest
import QtCore
import SCMixer.Settings
import "../../qml/dsp"
import "../../qml/dsp/DspSheetModel.js" as SheetModel

Item {
    width: 640
    height: 480
    DspSheetView {
        id: sheet
        anchors.fill: parent
        descriptors: ({implementation: {id:"test-model", synthDef:"mx_test_{width}", code:"in * gain"}})
        dspTarget: ({scope:"source", targetId:"src-33"})
        stage: "test-stage"
        context: ({width:4})
        notesLocation: testDspNotesLocation
    }
    Settings { id: previousFormat; category: "DSP"; location: testDspNotesLocation }
    QtObject {
        id: navigation
        signal sheetRequested(var payload)
        property var request: null
        onSheetRequested: payload => request = payload
    }
    DspSheetButton {
        id: shortcut
        visible: false
        descriptors: sheet.descriptors
        stage: "test-stage"
        dspTarget: sheet.dspTarget
        dspLibrary: navigation
        context: sheet.context
    }
    QtObject {
        id: catalog
        property bool connected: true
        property bool pending: false
        property string appliedId: ""
        property string appliedTarget: ""
        function apply(id, target) { appliedId = id; appliedTarget = target }
        property string copied: ""
        property var entries: [{id:"original", model:"BHiPass4", native:true, formula:"in", name:"BHiPass4", note:""}]
        signal completed(string action, var result)
        signal failed(string message)
        function variants(scope, stage, owner) { return catalog }
        function refresh() { Qt.callLater(() => completed("list", {})) }
        function helpUrl(name) { return "http://localhost/" + name }
        function duplicate(id) { copied = id }
    }
    QtObject {
        id: confirmedSources
        signal configurationChanged()
        property var rows: [
            {id:"src-33", displayName:"Mixxx", processing:{hp:{freq:60}}},
            {id:"src-42", displayName:"Piano", processing:{hp:{freq:90}}},
            {id:"src-99", displayName:"Indisponible", processing:{}}
        ]
        readonly property int count: rows.length
        function get(row) { return rows[row] }
    }
    QtObject {
        id: confirmedStore
        readonly property var sources: confirmedSources
        readonly property var master: ({compressor:{enabled:false}})
        readonly property var cue: ({compressor:{enabled:false}})
    }
    TestCase {
        name: "DspEmbedded"
        when: windowShown
        QtObject {
            id: oldHelp
            property string error: ""
            property bool loading: false
            property var document: ({})
            signal changed()
            function help(name, owner) { return oldHelp }
            function refresh() { Qt.callLater(() => { error = "illegal number"; changed() }) }
            function readHelp(name, owner, done) {
                done(true, "<!doctype html><h1>" + name + "</h1><p>Pitch shift effect.</p>")
            }
        }
        function test_helpFromHtmlEngine() {
            const component = Qt.createComponent("../../qml/dsp/DspHelpArticle.qml")
            const article = createTemporaryObject(component, sheet.parent, {width: 320, height: 300,
                className: "PitchShift", sheet: {dspLibrary: oldHelp}})
            verify(article)
            tryVerify(() => article.htmlArticle.includes("PitchShift"))
            verify(article.htmlArticle.includes("Pitch shift effect."))
        }
        function test_argumentFitsNarrowSheet() {
            const component = Qt.createComponent("../../qml/dsp/DspSheetView.qml")
            const narrow = createTemporaryObject(component, sheet.parent, {width: 280, height: 400,
                descriptors: parametersFixture.source.pitch, stage: "pitch", notesLocation: testDspNotesLocation})
            verify(narrow)
            const row = findChild(narrow, "dsp-argument-pitchDispersion")
            verify(row)
            const grid = row.children[0]
            tryCompare(grid, "columns", 1)
            compare(grid.children[0].lineCount, 1)
            narrow.width = 800
            tryCompare(grid, "columns", 4)
        }
        function test_contextualNavigation() {
            shortcut.openDspSheet(false)
            verify(!shortcut.popup)
            compare(navigation.request.stageRef.target, "src-33")
            compare(navigation.request.stageRef.def, "mx_test_4")
            const previous = sheet.sheet
            sheet.sheet = navigation.request.sheet
            shortcut.highlightControl("gain", true)
            compare(sheet.sheet.hoveredControl, "gain")
            shortcut.highlightControl("gain", false)
            compare(sheet.sheet.hoveredControl, "")
            sheet.sheet = previous
        }
        function test_stageRef() {
            const ref = sheet.sheet.stageRef
            compare(ref.scope, "source")
            compare(ref.stage, "test-stage")
            compare(ref.target, "src-33")
            compare(ref.model, "test-model")
            compare(ref.def, "mx_test_4")
            verify(!sheet.sheet.hasVariants)
            compare(SheetModel.graphName(sheet.sheet.implementation, {def:"mx_copy"}, 8), "mx_copy")
            compare(SheetModel.graphName(sheet.sheet.implementation, null, 0), "")
            compare(SheetModel.atWidth([{width:"mono"}, {width:"multichannel"}],4).length, 1)
        }
        function test_browseWithoutTarget() {
            const component = Qt.createComponent("../../qml/dsp/DspSheetView.qml")
            const dictionary = createTemporaryObject(component, sheet.parent, {width:600, height:400,
                descriptors:parametersFixture.source.hp, value:{model:"BHiPass4"}, dspLibrary:catalog,
                dspTarget:{scope:"source",targetId:""}, stage:"hp", notesLocation:testDspNotesLocation})
            verify(dictionary)
            const variantsTab = findChild(dictionary, "dsp-variants-tab")
            verify(variantsTab.visible)
            waitForPolish(variantsTab.parent)
            waitForRendering(dictionary)
            mouseClick(variantsTab)
            tryVerify(() => !!findChild(dictionary, "dsp-variant-picker")?.itemAt(0)?.checked)
            verify(!findChild(dictionary, "dsp-variant-apply").enabled)
            verify(!findChild(dictionary, "dsp-variant-copy-current").enabled)
            const clone = findChild(dictionary, "dsp-variant-copy-native")
            verify(clone.enabled)
            clone.clicked()
            compare(catalog.copied, "original")
        }
        function test_chooseConfirmedTarget() {
            const component = Qt.createComponent("../../qml/dsp/DspSheetView.qml")
            const dictionary = createTemporaryObject(component, sheet.parent, {width:600, height:400,
                descriptors:parametersFixture.source.hp, value:{model:"BHiPass4"}, dspLibrary:catalog,
                dspTarget:{scope:"source",targetId:""}, stage:"hp", store:confirmedStore, notesLocation:testDspNotesLocation})
            const oldEntries = catalog.entries
            try {
                catalog.entries = oldEntries.concat([{id:"copy", model:"BHiPass4", native:false,
                                                formula:"in", name:"Copie", note:"", settings:{}}])
                const tab = findChild(dictionary, "dsp-variants-tab")
                waitForPolish(tab.parent)
                waitForRendering(dictionary)
                mouseClick(tab)
                tryVerify(() => !!findChild(dictionary, "dsp-variant-picker")?.itemAt(1))
                findChild(dictionary, "dsp-variant-picker").itemAt(1).clicked()
                const choice = findChild(dictionary, "dsp-variant-target")
                const apply = findChild(dictionary, "dsp-variant-apply")
                compare(choice.count, 3)
                verify(!apply.enabled)
                choice.activated(2)
                compare(apply.label, "Appliquer à Piano")
                apply.clicked()
                compare(catalog.appliedTarget, "src-42")
                compare(catalog.appliedId, "copy")
                choice.activated(1)
                compare(apply.label, "Appliquer à Mixxx")
                apply.clicked()
                compare(catalog.appliedTarget, "src-33")
                choice.activated(0)
                verify(!apply.enabled)
                dictionary.stage = "compressor"
                dictionary.descriptors = parametersFixture.output.compressor
                dictionary.dspTarget = {scope:"output",targetId:""}
                waitForPolish(tab.parent)
                mouseClick(tab)
                tryVerify(() => findChild(dictionary, "dsp-variant-target")?.count === 3)
                const outputChoice = findChild(dictionary, "dsp-variant-target")
                compare(outputChoice.model[1].id, "master")
                compare(outputChoice.model[2].label, "Cue")
            } finally { catalog.entries = oldEntries }
        }
        function test_existingNotes() {
            const ref = {scope:"source", target:"src-33", stage:"filtre", model:"Essai", def:"mx_filtre_4"}
            const key = encodeURIComponent("/api/sources/processing/filtre|Essai")
            previousFormat.setValue(key, "Avant la mise à jour")
            previousFormat.sync()
            compare(NotesStore.key(ref), key)
            compare(NotesStore.read(testDspNotesLocation, ref), "Avant la mise à jour")
            verify(NotesStore.write(testDspNotesLocation, ref, "Modifiée"))
            previousFormat.sync()
            compare(previousFormat.value(key), "Modifiée")
        }
        function test_notesFollowStage() {
            const editor = findChild(sheet, "dsp-note-editor")
            sheet.stage = "alpha"
            editor.text = "A"
            sheet.stage = "beta"
            editor.text = "B"
            sheet.stage = "alpha"
            compare(editor.text, "A")
            sheet.stage = "test-stage"
        }
    }
}
