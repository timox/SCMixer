pragma ComponentBehavior: Bound
import QtQuick
import "../controls"

Badge {
    required property string kind
    tone: ["output", "exit"].includes(kind) ? "out" : kind === "entry" ? "source" : kind
    text: ({source: qsTr("ENTRÉE"), entry: qsTr("ENTRÉE"), bus: qsTr("TRANSIT"), output: qsTr("SORTIE"), exit: qsTr("SORTIE")})[kind] ?? kind
    small: true
}
