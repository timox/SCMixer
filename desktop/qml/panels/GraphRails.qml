import QtQuick
import QtQuick.Shapes
import SCMixer.Theme

Shape {
    id: rails
    required property var paths
    preferredRendererType: Shape.CurveRenderer
    containsMode: Shape.BoundingRectContains
    ShapePath {
        strokeWidth: Theme.graphStroke; strokeColor: Theme.textSecondary
        fillColor: "transparent"
        PathSvg { path: rails.paths.normal }
    }
    ShapePath {
        strokeWidth: Theme.graphStroke; strokeColor: Theme.nodeBusLine
        fillColor: "transparent"; strokeStyle: ShapePath.DashLine
        PathSvg { path: rails.paths.returnPath }
    }
    ShapePath {
        strokeWidth: Theme.graphStroke; strokeColor: Theme.controlBorder
        fillColor: "transparent"; strokeStyle: ShapePath.DashLine
        PathSvg { path: rails.paths.unknown }
    }
    ShapePath {
        strokeWidth: Theme.graphStroke; strokeColor: Theme.controlBorder
        fillColor: "transparent"
        PathSvg { path: rails.paths.silent }
    }
    ShapePath {
        strokeWidth: Theme.graphStrokeActive; strokeColor: Theme.stateOk
        fillColor: "transparent"
        PathSvg { path: rails.paths.sound }
    }
}

