import QtQuick
import QtQuick.Controls.Basic
import QtTest
TestCase {
    name: "Espaces"
    function findItem(root, predicate) {
        if (predicate(root)) return root
        for (const child of root.children || []) {
            const match = findItem(child,predicate)
            if (match) return match
        }
        return null
    }
    function test_rendu_data() { return ["Console", "Chaine", "Atelier"].map(x=>({tag:x})) }
    function test_rendu(data) {
        const c = Qt.createComponent("../"+data.tag+".qml")
        compare(c.status, Component.Ready, c.errorString())
        const w = createTemporaryObject(c, null)
        verify(w)
        wait(150)
        const image = grabImage(w.contentItem.parent)
        compare(image.width,w.width)
        const panel = findItem(w.contentItem, i => i.ouvert === true)
        verify(panel)
        const button = findItem(panel, i => i.Accessible.name === "Replier " + panel.titre)
        verify(button)
        mouseClick(button)
        compare(panel.ouvert, false)
        const reopen = findItem(w.menuBar, i => i.Accessible.name === "Rouvrir " + panel.titre)
        verify(reopen)
        waitForPolish(w.menuBar)
        wait(60)
        mouseClick(reopen)
        tryCompare(panel, "visible", true)
        const detach = findChild(panel, "detachButton")
        wait(60)
        mouseClick(detach)
        tryCompare(panel, "visible", false)
        verify(detach.Window.window !== w)
        tryCompare(detach.Window.window, "visible", true)
        detach.Window.window.close()
        tryCompare(panel, "visible", true)
        if (data.tag === "Atelier") {
            const display = findItem(w.contentItem, i => String(i.text).startsWith("Affichage"))
            const journal = findItem(w.contentItem, i => i.titre === "Journal")
            mouseClick(display)
            wait(0)
            const menu = findChild(display, 'displayMenu')
            verify(menu)
            tryCompare(menu,'opened',true)
            let opt = menu.itemAt(0)
            verify(opt)
            mouseClick(opt)
            tryCompare(journal, "visible", false)
            mouseClick(display)
            wait(0)
            tryCompare(menu,'opened',true)
            let reset = menu.itemAt(2)
            verify(reset)
            mouseClick(reset)
            tryCompare(journal, "visible", true)
        }
        if (data.tag === "Console") {
            const sources = w.panneaux[0]
            const sorties = w.panneaux[1]
            const cible = w.panneaux[2]
            const h = sources.height
            sorties.ouvert = false
            tryVerify(() => sources.height > h + 100)
            sorties.ouvert = true
            const widthBefore = sources.width
            const divider = sources.mapToItem(w.contentItem, sources.width + 4, 25)
            mouseDrag(w.contentItem, divider.x, divider.y, -120, 0)
            tryVerify(() => sources.width < widthBefore - 80)
            cible.ouvert = false
            w.panneaux[3].ouvert = false
            tryVerify(() => sources.width > widthBefore + 100)
            cible.ouvert = true
            tryCompare(cible, "visible", true)
        }
        wait(80)
        const source = w.panneaux[0]
        const destination = w.panneaux[data.tag === "Atelier" ? 3 : 2]
        const corner = findItem(w.contentItem, i => i.panel === source && i.surface && i.visible)
        verify(corner)
        const start = corner.mapToItem(w.contentItem, corner.width / 2, corner.height / 2)
        const widthBeforeDrag = source.width
        const heightBeforeDrag = source.height
        mouseDrag(w.contentItem, start.x, start.y, 36, -36)
        tryVerify(() => source.width > widthBeforeDrag + 25 && source.height < heightBeforeDrag - 25)
        const depart = source.SplitView.view
        const arrivee = destination.SplitView.view
        const grip = findChild(source, "dragTitle")
        const a = grip.mapToItem(w.contentItem, grip.width / 2, grip.height / 2)
        const b = destination.mapToItem(w.contentItem, destination.width / 2, destination.height / 2)
        mouseDrag(w.contentItem, a.x, a.y, b.x - a.x, b.y - a.y)
        tryVerify(() => source.SplitView.view === arrivee && destination.SplitView.view === depart)
        verify(source.visible && destination.visible)
        w.width = w.minimumWidth
        w.height = w.minimumHeight
        wait(60)
        compare(grabImage(w.contentItem.parent).width,w.minimumWidth)
    }
}
