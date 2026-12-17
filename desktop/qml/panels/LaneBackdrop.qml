pragma ComponentBehavior: Bound
import QtQuick
import SCMixer.Theme

// La grille reste visible sous le voile. Les blocs et les liaisons gardent leur opacité.
Rectangle {
    required property string kind
    readonly property color header: kind === "source" ? Theme.catSourceBg : kind === "bus" ? Theme.catBusBg : Theme.catOutBg
    readonly property color stripe: kind === "source" ? Theme.catSource : kind === "bus" ? Theme.catBus : Theme.catOut
    anchors.fill: parent
    color: kind === "source" ? Theme.laneSourceTint : kind === "bus" ? Theme.laneBusTint : Theme.laneOutputTint
}
