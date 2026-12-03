import SCMixer.Theme
import QtQuick
import QtQuick.Shapes

Rectangle {
    id: badge
    property string glyphRole: "synth"
    implicitWidth: 24
    implicitHeight: 24
    radius: Math.min(width, height) / 2

    readonly property string styleKey: {
        const key = "node" + glyphRole.charAt(0).toUpperCase() + glyphRole.slice(1)
        return Theme[key + "Glyph"] && Theme[key] && Theme[key + "Bg"] && Theme[key + "Line"]
                ? key : "nodeGeneric"
    }
    color: Theme[styleKey + "Bg"]
    border.color: Theme[styleKey + "Line"]
    Shape {
        width: 24
        height: 24
        anchors.centerIn: parent
        scale: Math.min(badge.width, badge.height) / 32
        ShapePath {
            fillColor: "transparent"
            strokeColor: Theme[badge.styleKey]
            strokeWidth: 1.8
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: Theme[badge.styleKey + "Glyph"] }
        }
    }
}
