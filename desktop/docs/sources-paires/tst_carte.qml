import QtQuick
import QtQuick.Controls
import QtTest
import "../../qml/tabs"
import "../../qml/controls"
import "../../tests/qml/fixtures/TraktorInputs.js" as Traktor
import SCMixer.Theme

TestCase {
    name: "CaptureCarteTraktor"
    when: windowShown

    ApplicationWindow {
        id: window
        width: 1280
        height: 760
        visible: true
        color: Theme.surfaceBase
        palette: MixerPalette {}
        ConsoleTab {
            id: consoleTab
            anchors.fill: parent
            store: testStore
            client: commands
            sourceCommands: commands
        }
    }

    QtObject {
        id: commands
        function preview(id, body, owner, done) {
            const source = Traktor.sources().find(s => s.id === id)
            done(source, "")
        }
    }

    function test_capture() {
        const state = JSON.parse(JSON.stringify(stateFixture))
        const template = state.sources[0]
        state.sources = Traktor.sources().map(s => Object.assign({}, template, s))
        state.inputDevice.inputChannelCount = 256
        state.inputDevice.pairAlignment = "any"
        testBridge.applyState(state)
        const dialog = consoleTab.dialog
        dialog.openFor(consoleTab.sourceAt("src-11"))
        tryVerify(() => dialog.opened && dialog.previewSource?.id === "src-11")
        const cell = findChild(dialog.contentItem, "channel-cell-11")
        verify(cell)
        mouseMove(cell, cell.width / 2, cell.height / 2)
        const tooltip = findChild(dialog.contentItem, "channel-map-tooltip")
        verify(tooltip)
        tryVerify(() => tooltip.opened && tooltip.text.includes("11–12"))
        waitForRendering(tooltip.contentItem)
        const file = Qt.resolvedUrl("traktor-256.png").toString()
        grabImage(window.contentItem.parent).save(decodeURIComponent(file.slice(8)))
    }
}
