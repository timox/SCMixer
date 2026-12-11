import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import SCMixer.Theme

Item {
    id: badge

    property string kind
    property int size: Theme.graphBadgeSize
    readonly property var descriptor: Theme.graphBadgeKinds[Theme.graphBadgeKind(kind)]
    readonly property real drawingScale: implicitWidth / Theme.graphBadgeViewBox

    implicitWidth: Math.max(Theme.graphBadgeSizeSmall, size)
    implicitHeight: implicitWidth
    Layout.minimumWidth: implicitWidth
    Layout.maximumWidth: implicitWidth
    Layout.minimumHeight: implicitHeight
    Layout.maximumHeight: implicitHeight
    Accessible.ignored: true

    Shape {
        width: Theme.graphBadgeViewBox
        height: width
        transformOrigin: Item.TopLeft
        scale: badge.drawingScale
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            fillColor: Theme[badge.descriptor.family + "Bg"]
            strokeColor: Theme[badge.descriptor.family + "Line"]
            strokeWidth: Theme.graphBadgeOutlineStroke
            strokeStyle: badge.descriptor.dashed ? ShapePath.DashLine : ShapePath.SolidLine
            dashPattern: Theme.graphBadgeDash
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: badge.descriptor.shape }
        }
        ShapePath {
            fillColor: "transparent"
            strokeColor: Theme[badge.descriptor.family]
            strokeWidth: Theme.graphBadgeGlyphStroke
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: badge.descriptor.glyph }
        }
    }
}
