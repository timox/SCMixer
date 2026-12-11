import QtQuick
import QtQuick.Layouts
import SCMixer.Theme

GridLayout {
    id: view
    required property var store
    required property bool running
    columns: 3
    columnSpacing: Theme.graphControlGap
    Repeater {
        model: ["", qsTr("Crête G/D · dBFS"), qsTr("RMS G/D · dBFS"), "Master", "peakDb", "rmsDb", "Cue", "peakDb", "rmsDb"]
        Text {
            required property int index
            required property string modelData
            readonly property var meter: index > 2 && index % 3 !== 0 ? view.store?.meterModel(index < 6 ? "master" : "cue") : null
            function format(channel) {
                const value = meter?.levels[channel]?.[modelData]
                return view.running && Number.isFinite(value) ? Number(value).toLocaleString(Qt.locale(), "f", 1) : "—"
            }
            Layout.fillWidth: true
            color: index < 3 ? Theme.textSecondary : Theme.textPrimary
            font.family: index % 3 ? Theme.fontMono : Theme.fontSans
            font.pixelSize: index % 3 ? Theme.fontMonoNormal : Theme.fontSmall
            text: index < 3 || index % 3 === 0 ? modelData : format("left") + " / " + format("right")
            Accessible.name: index > 2 && index % 3 ? text + " dBFS" : text
        }
    }
}
