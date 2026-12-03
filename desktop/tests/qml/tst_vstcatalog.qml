import QtQuick
import QtTest
import "../../qml/tabs"

Item {
    id: view
    width: 900
    height: 600
    property var fixtures: [
        {name:"Voile", path:"D:/Audio/Racine.vst3"},
        {name:"Terre", path:"d:/audio/Marbre/Trace.vst3"},
        {name:"Eau", path:"D:/Audio/Nested/Forêt/Bois.vst3"}
    ]
    QtObject {
        id: api
        property bool connected: true
    }
    QtObject {
        id: library
        property var document
        property bool loading: false
        property string error: ""
        property var saved: null
        function refresh() {}
        function save(dirs, blocked) { saved = blocked }
    }
    Component {
        id: catalogue
        VstCatalogTab {
            client: api
            catalog: library
            width: view.width
            height: view.height
            sourceName: "Radio"
            onEffectChosen: path => selectedPath = path
            property string inserted: ""
            onInsertRequested: path => inserted = path
        }
    }
    TestCase {
        name: "CatalogueEffets"
        when: windowShown
        function init() {
            library.saved = null
            library.document = { directories:["D:/Audio/Nested"], defaultDirectories:["D:/Audio"],
                blacklist:[], effects:view.fixtures, issues:[] }
        }
        function test_groupsAndSearch() {
            const panel = createTemporaryObject(catalogue, view)
            verify(panel)
            compare(panel.shown.filter(row => row.header).map(row => row.group), ["", "Marbre", "Forêt"])
            compare(panel.inventory[2].location, "Forêt\\Bois.vst3")
            const search = findChild(panel, "vst-search")
            for (const word of ["terre", "marbre", "trace.vst3"]) {
                search.text = word
                compare(panel.shown.filter(row => !row.header).map(row => row.name), ["Terre"])
            }
            search.text = "introuvable"
            compare(panel.shown.length, 0)
            search.clear()
            panel.collapsed = [panel.inventory[1].key]
            compare(panel.shown.length, 5)
            mouseClick(findChild(panel, "vst-group"))
            compare(panel.shown.length, 3)
        }
        function test_keyboardConfirmationAndNarrowActions() {
            const panel = createTemporaryObject(catalogue, view)
            verify(panel)
            const list = findChild(panel, "vst-effects")
            list.forceActiveFocus()
            keyClick(Qt.Key_Down)
            compare(panel.selectedPath, view.fixtures[0].path)
            const first = list.itemAtIndex(1)
            tryVerify(() => !!findChild(first, "vst-insert-action"))
            const primary = findChild(first, "vst-insert-action")
            compare(primary.label, "Insérer dans Radio")
            const other = list.itemAtIndex(3)
            verify(!findChild(other, "vst-insert-action"))
            for (const why of ["Moteur arrêté", "Hôte indisponible", "Source mono"]) {
                panel.insertionProblem = why
                verify(!primary.enabled)
                keyClick(Qt.Key_Return)
                compare(panel.inserted, "")
            }
            panel.insertionProblem = ""
            keyClick(Qt.Key_Return)
            compare(panel.inserted, view.fixtures[0].path)
            keyClick(Qt.Key_Delete)
            const confirm = findChild(panel, "vst-exclusion-dialog")
            tryCompare(confirm, "opened", true)
            compare(library.saved, null)
            confirm.accept()
            compare(library.saved, [view.fixtures[0].path])
            compare(panel.inventory.length, 3)
            panel.width = 355
            waitForPolish(panel)
            tryCompare(primary, "visible", false)
            verify(findChild(first, "vst-effect-menu").visible)
        }
        function test_blacklistOnlyUpdatesAfterConfirmationFromEngine() {
            const panel = createTemporaryObject(catalogue, view)
            panel.width = 355
            mouseClick(findChild(panel, "vst-section-2"))
            const path = "D:/Audio/Ancien.vst3"
            findChild(panel, "vst-path-entry").text = path
            mouseClick(findChild(panel, "vst-path-add"))
            compare(library.saved, [path])
            const settings = findChild(panel, "vst-catalog-rows")
            compare(settings.count, 0)
            library.document = Object.assign({}, library.document, {blacklist: [path]})
            tryCompare(settings, "count", 1)
            tryVerify(() => !!settings.itemAtIndex(0))
            mouseClick(findChild(settings.itemAtIndex(0), "vst-row-action"))
            compare(library.saved, [])
            compare(settings.count, 1)
        }
        function test_unknownPublishedStatusIsReadOnly() {
            const effect = Object.assign({}, view.fixtures[0], {status:"indéterminé"})
            library.document = Object.assign({}, library.document, {effects:[effect]})
            const panel = createTemporaryObject(catalogue, view)
            panel.selectedPath = effect.path
            const list = findChild(panel, "vst-effects")
            tryVerify(() => !!list.itemAtIndex(1))
            verify(!findChild(list.itemAtIndex(1), "vst-insert-action").enabled)
            list.forceActiveFocus()
            keyClick(Qt.Key_Return)
            compare(panel.inserted, "")
        }
        function test_namesAndColumnsAlignAtAllWidths() {
            const panel = createTemporaryObject(catalogue, view)
            panel.grouped = false
            panel.selectedPath = view.fixtures[0].path
            const list = findChild(panel, "vst-effects")
            for (const width of [1280, 900, 355]) {
                panel.width = width
                for (const index of [0, 1]) {
                    tryVerify(() => !!list.itemAtIndex(index))
                    const row = list.itemAtIndex(index)
                    const name = findChild(row, "vst-effect-name")
                    const path = findChild(row, "vst-effect-location")
                    const status = findChild(row, "vst-effect-state")
                    const heading = findChild(panel, "vst-state-heading")
                    tryVerify(() => name.width >= name.implicitWidth)
                    tryVerify(() => Math.abs(status.mapToItem(panel, 0, 0).x - heading.mapToItem(panel, 0, 0).x) <= 1)
                    if (width === 355) {
                        tryCompare(path, "visible", false)
                    } else {
                        verify(path.width >= 120)
                        const pathHeading = findChild(panel, "vst-location-heading")
                        verify(Math.abs(path.mapToItem(panel, 0, 0).x - pathHeading.mapToItem(panel, 0, 0).x) <= 1)
                    }
                }
            }
        }
        function test_twoThousandEntriesStayVirtual() {
            const effects = Array.from({length:2000}, (_, i) => ({name:"Module " + i,path:"D:/Audio/" + i + ".vst3"}))
            library.document = Object.assign({}, library.document, {effects})
            const panel = createTemporaryObject(catalogue, view)
            const list = findChild(panel, "vst-effects")
            tryCompare(list, "count", 2001)
            verify(!list.itemAtIndex(1500))
            list.positionViewAtIndex(1500, ListView.Center)
            tryVerify(() => !!list.itemAtIndex(1500))
            verify(!list.itemAtIndex(0))
        }
    }
}
