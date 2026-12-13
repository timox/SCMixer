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
        signal eventReceived(string type, var data)
    }
    QtObject {
        id: library
        property var document
        property bool loading: false
        property string error: ""
        property var saved: null
        property int exclusions: 0
        property int refreshes: 0
        function refresh() { ++refreshes }
        function save(dirs, blocked) { saved = blocked }
        function exclude(files) { ++exclusions; saved = files }
        function rescan(files) { saved = files }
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
            library.loading = false
            library.saved = null
            library.exclusions = 0
            library.document = { directories:["D:/Audio/Nested"], defaultDirectories:["D:/Audio"],
                blacklist:[], effects:view.fixtures, issues:[] }
        }
        function test_finAnalysePendantLecture() {
            const panel = createTemporaryObject(catalogue, view)
            verify(panel.visible)
            library.loading = true
            const before = library.refreshes
            api.eventReceived("presets.changed", {})
            compare(library.refreshes, before)
            // ApiDocument regroupe les demandes en attente pendant la lecture courante.
            api.eventReceived("vstCatalog.changed", {id: "catalog", revision: 2, scanning: false})
            compare(library.refreshes, before + 1)
            panel.visible = false
            api.eventReceived("vstCatalog.changed", {id: "catalog", revision: 3})
            compare(library.refreshes, before + 1)
        }
        function test_incidentsGroupedExclusionAndDetail() {
            const issues = Array.from({length:8}, (_, i) => ({id:"id"+i, file:"D:/Audio/Dossier/"+i+".vst3",
                name:"Effet "+i, folder:"Dossier",stage:"analysis",raw:"texte sans code",
                cause:{key:i<7?"timeout":"other",label:i<7?"Délai":"Autre", code:null, detail:""}}))
            library.document = Object.assign({},library.document,{issues})
            const panel = createTemporaryObject(catalogue,view)
            panel.section = 3
            const list = findChild(panel,"vst-incidents")
            tryCompare(list, "count", 12)
            compare(list.model[0].cause.key,"timeout")
            compare(list.model[0].count,7)
            list.currentIndex = 0
            list.forceActiveFocus()
            keyClick(Qt.Key_Delete)
            const confirmation = findChild(panel,"vst-exclusion-dialog")
            tryCompare(confirmation,"opened",true)
            compare(library.exclusions,0)
            confirmation.accept()
            compare(library.exclusions,1)
            compare(library.saved,issues.slice(0,7).map(i=>i.file))
            compare(list.count,12)
            list.currentIndex = 2
            list.forceActiveFocus()
            keyClick(Qt.Key_Return)
            tryVerify(() => list.currentItem.detailed)
            verify(!findChild(panel,"vst-incident-retry"))
            const retryAll = findChild(panel,"vst-incidents-retry")
            verify(!retryAll.visible)
            const retryable = issues.map((issue,i) => Object.assign({},issue,{canRescan:i < 2}))
            library.document = Object.assign({},library.document,{issues:retryable})
            tryCompare(retryAll,"visible",true)
            mouseClick(retryAll)
            compare(library.saved,issues.slice(0,2).map(i=>i.file))
            tryVerify(() => !!findChild(panel,"vst-incident-retry"))
            mouseClick(findChild(panel,"vst-incident-retry"))
            compare(library.saved,[issues[0].file])
            findChild(panel,"vst-incident-search").text = "Effet 6"
            tryCompare(list,"count",3)
            mouseClick(findChild(panel,"vst-group"))
            tryCompare(list,"count",2)
            compare(list.model[0].kind,"folder")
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
