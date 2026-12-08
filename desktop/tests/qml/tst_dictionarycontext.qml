import QtQuick
import QtTest
import SCMixer.Settings
import "../../qml/tabs"

Item {
    width: 1280
    height: 800
    Component { id: factory; DspDictionaryTab { parameters: parametersFixture; width: 1280; height: 800 } }
    QtObject {
        id: library
        property bool connected: true
        property bool pending: false
        property var copies: []
        property var entries: [{id:"original", model:"BHiPass", name:"BHiPass", native:true, formula:"in"}]
        signal completed(string action, var entry)
        signal failed(string message)
        function variants(scope, stage, owner) { return library }
        function refresh() { Qt.callLater(() => completed("list", {})) }
        function duplicate(id) { copies = copies.concat([id]) }
    }
    TestCase {
        name: "DictionnaireContexte"
        when: windowShown

        function test_collapseAndReopenPanels() {
            const page = createTemporaryObject(factory, parent)
            page.selectedKey = "source.pitch"
            const stages = findChild(page, "dictionary-toggle-stages")
            const context = findChild(page, "dictionary-toggle-context")
            const sheet = findChild(page, "dictionary-sheet")
            const sidebar = findChild(page, "dictionary-context")
            const stageList = findChild(page, "dictionary-stages")
            tryVerify(() => sidebar.visible && stageList.visible)
            const originalWidth = sheet.width
            stages.forceActiveFocus()
            keyClick(Qt.Key_Space)
            tryVerify(() => !stageList.visible && stages.activeFocus)
            mouseClick(context)
            tryVerify(() => !sidebar.visible && sheet.width > originalWidth)
            compare(sheet.sheet.stage, "pitch")
            context.forceActiveFocus()
            keyClick(Qt.Key_Space)
            tryVerify(() => sidebar.visible && context.activeFocus)
            mouseClick(stages)
            tryVerify(() => stageList.visible)
            page.width = 355
            tryVerify(() => sheet.visible && !sidebar.visible && !stageList.visible)
            mouseClick(stages)
            tryVerify(() => stageList.visible && !sheet.visible)
            mouseClick(context)
            tryVerify(() => sidebar.visible && !stageList.visible)
            mouseClick(context)
            tryVerify(() => sheet.visible && !sidebar.visible)
            compare(sheet.sheet.stage, "pitch")
        }

        function test_copyPublishedModelFromContext() {
            library.copies = []
            const page = createTemporaryObject(factory, parent, {dspLibrary: library})
            page.selectedKey = "source.hp"
            const central = findChild(page, "dictionary-sheet")
            tryCompare(central.sheet, "stage", "hp")
            const create = findChild(page, "dictionary-create-variant")
            verify(create.visible && create.enabled)
            waitForPolish(create.parent)
            waitForRendering(page)
            mouseClick(create)
            tryCompare(central, "activeSection", 2)
            tryCompare(library, "copies", ["original"])
        }

        function test_codeNotesAndHelpFollowSelection() {
            const page = createTemporaryObject(factory, parent)
            const central = findChild(page, "dictionary-sheet")
            verify(central)
            central.sheet.notesLocation = testDspNotesLocation
            page.selectedKey = "output.sideHpf"
            tryCompare(central.sheet, "stage", "sideHpf")
            const sidebar = findChild(page, "dictionary-context")
            tryVerify(() => !!sidebar.item)
            verify(sidebar.item.sharedRegion)
            const code = findChild(sidebar, "dictionary-context-code")
            compare(code.highlight, null)
            verify(code.code.includes("~mxOutputDef"))
            const note = findChild(findChild(sidebar, "dictionary-context-notes"), "dsp-note-editor")
            const ref = central.sheet.stageRef
            const before = NotesStore.read(testDspNotesLocation, ref)
            note.text = "Repère personnel du passe-haut latéral"
            compare(NotesStore.read(testDspNotesLocation, ref), note.text)
            const help = findChild(central, "dsp-help-tab")
            verify(help.enabled && help.visible)
            waitForPolish(help.parent)
            waitForRendering(page)
            mouseClick(help)
            tryCompare(central, "activeSection", 4)
            verify(sidebar.visible)
            compare(sidebar.item.sheet, central.sheet)
            page.selectedKey = "source.pitch"
            tryCompare(central.sheet, "stage", "pitch")
            verify(!sidebar.item.sharedRegion)
            compare(code.highlight.from, parametersFixture.source.pitch.implementation.sourceRanges[0].from)
            compare(code.firstLine, code.highlight.from)
            verify(note.text !== "Repère personnel du passe-haut latéral")
            page.selectedKey = "output.sideHpf"
            tryCompare(note, "text", "Repère personnel du passe-haut latéral")
            note.text = before
            page.width = 355
            tryCompare(sidebar, "active", false)
            mouseClick(findChild(central, "dsp-notes-tab"))
            tryCompare(central, "activeSection", 3)
            compare(findChild(central, "dsp-note-editor").text, before)
        }
    }
}
