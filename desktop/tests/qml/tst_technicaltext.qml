import QtQuick
import QtTest
import "../../qml/controls"

Item {
    width: 360
    height: 260
    CodeView {
        id: listing
        width: 250
        code: "x < 3\n\t" + "variable ".repeat(100) + "\n// fin"
        highlight: ({from: 2, to: 2})
    }
    MonoLine {
        id: journal
        width: 355
        anchors.top: listing.bottom
        stamp: "19:00:00.001"
        source: "sclang"
        text: "    début du message " + "autre mot ".repeat(20)
    }
    TestCase {
        name: "TechnicalText"
        when: windowShown
        TextEdit { id: clipboardReader; visible: false }
        function test_copyCode() {
            const copy = findChild(listing, "copy-code")
            mouseClick(copy)
            compare(copy.text, "Code copié")
            clipboardReader.paste()
            compare(clipboardReader.text, listing.code)
        }
        function test_code() {
            const scroll = findChild(listing, "code-scroll")
            tryVerify(() => scroll.contentWidth > listing.width)
            const a = findChild(listing, "code-line-1")
            const b = findChild(listing, "code-line-2")
            compare(a.height, b.height)
            compare(a.marked, false)
            compare(b.marked, true)
            verify(listing.colored('"<tag>"').includes("&lt;tag&gt;"))
            listing.highlight = null
            compare(b.marked, false)
        }
        function test_log() {
            const msg = findChild(journal, "mono-message")
            verify(msg.text.startsWith("    "))
            compare(msg.wrapMode, Text.Wrap)
            tryVerify(() => msg.lineCount > 1)
            journal.text = "a".repeat(200)
            tryVerify(() => msg.lineCount > 1)
        }
    }
}
