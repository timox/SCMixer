import QtQuick
import QtTest
import "../../qml/controls"

Item {
    width: 500
    height: 320
    RangeControl {
        id: volume
        width: 60
        height: 160
        confirmedValue: 0.5
        property var values: []
        onMoved: v => values.push(v)
    }
    ModelSelector {
        id: models
        x: 80
        options: ["A", "B"]
        confirmedValue: "A"
        property string requested: ""
        onSelected: value => requested = value
    }
    ErrorBanner {
        id: error
        width: 360
        y: 180
        text: "Erreur de lecture"
    }
    TestCase {
        name: "Ergonomie"
        when: windowShown
        function test_wheel() {
            for (let i = 0; i < 5; ++i) mouseWheel(volume, 20, 40, 0, -120)
            mouseWheel(volume, 20, 40, 120, 0, Qt.NoButton, Qt.ControlModifier)
            compare(volume.values.length, 0)
            mouseWheel(volume, 20, 40, 0, -120, Qt.NoButton, Qt.ControlModifier)
            mouseWheel(volume, 20, 40, 0, -120, Qt.NoButton, Qt.ControlModifier | Qt.ShiftModifier)
            compare(volume.values.length, 2)
            fuzzyCompare(volume.values[0], 0.48, 0.0001)
            fuzzyCompare(volume.values[1], 0.498, 0.0001)
        }
        function test_keyboard() {
            compare(error.timeoutMs, 0)
            verify(error.visible)
            findChild(error, "close-error").forceActiveFocus(Qt.TabFocusReason)
            keyClick(Qt.Key_Space)
            verify(!error.visible)
            const option = findChild(models, "option-B")
            verify(option.activeFocusOnTab)
            option.forceActiveFocus(Qt.TabFocusReason)
            keyClick(Qt.Key_Return)
            compare(models.requested, "B")
        }
    }
}
