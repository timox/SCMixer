import QtQuick
import QtTest
import "../../qml/tabs"

Item {
    width: 900
    height: 720
    QtObject {
        id: player
        property var audition: ({})
        property var started: []
        function startAudition(id, host, aux, channels) {
            started = [id, host, aux, channels]
            audition = {phase:"playing"}
        }
        function stopAudition() { audition = ({}) }
    }
    VstAudition { id: listen; width: parent.width; modelId:"preset-1"; resource:player }
    TestCase {
        name: "Audition"
        when: windowShown
        function test_temporarySources() {
            const panel = listen
            const mode = findChild(panel, "audition-source")
            const play = findChild(panel, "audition-play")
            for (const channels of [0, 1, 2]) {
                panel.files = ["host.wav", "aux.wav"]
                mode.currentIndex = channels
                waitForPolish(panel)
                mouseClick(play)
                compare(player.started, ["preset-1", channels ? "" : "host.wav", "aux.wav", channels])
                panel.visible = false
                tryCompare(panel, "visible", false)
                compare(panel.files, ["", ""])
                compare(mode.currentIndex, 0)
                verify(!player.audition.phase)
                if (channels < 2) {
                    panel.visible = true
                    verify(!play.enabled)
                }
            }
        }
    }
}
