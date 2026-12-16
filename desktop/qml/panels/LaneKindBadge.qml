pragma ComponentBehavior: Bound
import QtQuick
import "../controls"

Badge {
    required property string kind
    tone: kind === "output" ? "out" : kind
    text: ({source: qsTr("ENTRÉE"), bus: qsTr("TRANSIT"), output: qsTr("SORTIE")})[kind] ?? kind
    small: true
}
