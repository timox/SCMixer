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
        source: ["#c5edcd", "#293e31", "#7baa86", "M2 12h4l2-7 4 14 3-10 2 3h5"],
        output: ["#f4d0e3", "#44303e", "#b68ba3", "M2 9h5l6-5v16l-6-5H2zm14-1q6 4 0 8"],
        synth: ["#c6e4ff", "#28394c", "#7999b5", "M3 6h18M3 12h18M3 18h18M8 3v6m8 0v6m-7 0v6"],
        vst: ["#e6d6ff", "#3d324c", "#a393b8", "M8 2v5m8-5v5M5 7h14v4a7 7 0 0 1-14 0zM12 18v4"],
        merge: ["#ffd8ce", "#493531", "#b68d80", "M2 5h4l8 7h8M2 19h4l8-7"],
        group: ["#bce9e5", "#263f3e", "#82aaa6", "M2 5h6l2 2h12v13H2z"],
        bus: ["#f6dda6", "#403726", "#bca16c", "M2 8h20M2 16h20M5 5v6m14 2v6"]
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
