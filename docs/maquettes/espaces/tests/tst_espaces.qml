import QtQuick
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
        const button = findItem(panel, i => i.checkable === true)
        verify(button)
        mouseClick(button)
        compare(panel.ouvert, false)
        mouseClick(button)
        compare(panel.ouvert, true)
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
        w.width = w.minimumWidth
        w.height = w.minimumHeight
        wait(60)
        compare(grabImage(w.contentItem.parent).width,w.minimumWidth)
    }
}
