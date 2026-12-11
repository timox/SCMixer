import QtQuick

QtObject {
    required property var position
    required property list<real> ticks

    function coordinate(value: real, start: real, end: real): real {
        return start + (end - start) * position(value);
    }
}
