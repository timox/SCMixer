import QtQuick
import QtQuick.Layouts
import SCMixer.Theme
import "../controls"

RowLayout {
    id: monitor
    required property var view
    required property var lane
    property bool frame: false
    spacing: Theme.space2
    Toggle {
        objectName: monitor.frame ? "lane-frame-mute-" + (monitor.lane?.id ?? "") : "lane-map-mute"
        visible: !!monitor.lane?.canMute
        enabled: monitor.view.editable
        checked: !!monitor.lane?.mute
        label: qsTr("Muet")
        hint: qsTr("Couper ou rétablir tout le couloir")
        Accessible.name: qsTr("Muet · %1").arg(monitor.lane?.name ?? "")
        onColor: Theme.mute
        onToggled: on => monitor.view.monitor(monitor.view.rowOf(monitor.lane.id), {mute:on}, false)
    }
    Toggle {
        objectName: monitor.frame ? "lane-frame-solo-" + (monitor.lane?.id ?? "") : "lane-map-solo"
        visible: !!monitor.lane?.canSolo
        enabled: monitor.view.editable
        checked: !!monitor.lane?.solo
        label: qsTr("Solo")
        Accessible.name: qsTr("Solo · %1").arg(monitor.lane?.name ?? "")
        onToggled: on => monitor.view.monitor(monitor.view.rowOf(monitor.lane.id), {solo:on}, false)
    }
}
