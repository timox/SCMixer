pragma ComponentBehavior: Bound
import QtQuick
import SCMixer.Theme

// La grille reste visible sous le voile. Les blocs et les liaisons gardent leur opacité.
Rectangle {
    required property string kind
    anchors.fill: parent
    color: kind === "source" ? Theme.laneSourceTint : kind === "bus" ? Theme.laneBusTint : "transparent"
}
