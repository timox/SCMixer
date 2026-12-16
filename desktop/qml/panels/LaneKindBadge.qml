pragma ComponentBehavior: Bound
import QtQuick
import "../controls"

Badge {
    required property string kind
    tone: kind === "output" ? "out" : kind
    text: ({source: qsTr("SOURCE"), bus: qsTr("BUS"), output: qsTr("SORTIE")})[kind] ?? kind
    small: true
}
