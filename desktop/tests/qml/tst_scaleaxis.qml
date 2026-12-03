import QtQuick
import QtTest
import "../../qml/controls"

TestCase {
    name: "Graduation"
    ScaleAxis {
        id: axis
        ticks: [1, 10, 100]
        position: value => Math.log10(value) / 2
    }
    function test_customPositionsAndInvertedAxis() {
        compare(axis.coordinate(axis.ticks[0], 10, 210), 10);
        compare(axis.coordinate(axis.ticks[1], 10, 210), 110);
        compare(axis.coordinate(axis.ticks[2], 210, 10), 10);
    }
}
