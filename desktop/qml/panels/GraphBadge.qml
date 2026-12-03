import SCMixer.Theme
import QtQuick
import QtQuick.Shapes

Rectangle {
    id: badge
    property string glyphRole: "synth"
    implicitWidth: 24
    implicitHeight: 24
    radius: Math.min(width, height) / 2

    readonly property var design: styles[glyphRole] || styles.synth
    readonly property var styles: ({
        source: [Theme.badgeSourceIcon, Theme.badgeSourceFill, Theme.badgeSourceBorder, "M2 12h4l2-7 4 14 3-10 2 3h5"],
        output: [Theme.badgeOutputIcon, Theme.badgeOutputFill, Theme.badgeOutputBorder, "M2 9h5l6-5v16l-6-5H2zm14-1q6 4 0 8"],
        synth: [Theme.badgeSynthIcon, Theme.badgeSynthFill, Theme.badgeSynthBorder, "M3 6h18M3 12h18M3 18h18M8 3v6m8 0v6m-7 0v6"],
        vst: [Theme.badgeVstIcon, Theme.badgeVstFill, Theme.badgeVstBorder, "M8 2v5m8-5v5M5 7h14v4a7 7 0 0 1-14 0zM12 18v4"],
        merge: [Theme.badgeMergeIcon, Theme.badgeMergeFill, Theme.badgeMergeBorder, "M2 5h4l8 7h8M2 19h4l8-7"],
        group: [Theme.badgeGroupIcon, Theme.badgeGroupFill, Theme.badgeGroupBorder, "M2 5h6l2 2h12v13H2z"],
        bus: [Theme.badgeBusIcon, Theme.badgeBusFill, Theme.badgeBusBorder, "M2 8h20M2 16h20M5 5v6m14 2v6"]
    })
    color: design[1]
    border.color: design[2]
    Shape {
        width: 24
        height: 24
        anchors.centerIn: parent
        scale: Math.min(badge.width, badge.height) / 32
        ShapePath {
            fillColor: "transparent"
            strokeColor: badge.design[0]
            strokeWidth: 1.8
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: badge.design[3] }
        }
    }
}
