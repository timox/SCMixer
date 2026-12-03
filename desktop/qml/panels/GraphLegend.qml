pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Shapes
import SCMixer.Theme

Flow {
    id: legend
    required property var kinds
    required property bool hasLane
    required property bool hasSelection
    required property bool hasJunction
    required property int passages
    required property var states
    spacing: Theme.graphSectionGap
    readonly property var knownKinds: Array.from(new Set(kinds.map(kind => Theme.graphBadgeKind(kind))))
    component Caption: Label { font.pixelSize: Theme.fontCaption; color: Theme.textSecondary }
    Caption { text: qsTr("⇥ Lecture   ⇤ Écriture") }
    RowLayout {
        spacing: Theme.graphControlGap
        Rectangle { implicitWidth:Theme.graphPinSize; implicitHeight:implicitWidth; radius:width/2; color:Theme.stateOk }
        Caption { text:qsTr("Traitement actif") }
    }
    Repeater {
        model: legend.knownKinds
        delegate: RowLayout {
            required property string modelData
            spacing: Theme.graphControlGap
            GraphBadge { kind: parent.modelData; size: Theme.graphBadgeSizeSmall }
            Caption { text: Theme.graphBadgeKinds[parent.modelData].label }
        }
    }
    RowLayout {
        visible: legend.hasJunction
        spacing: Theme.graphControlGap
        Rectangle {
            implicitWidth: Theme.graphPinSize
            implicitHeight: implicitWidth
            radius: width / 2
            color: Theme.textSecondary
            border.width: Theme.graphStroke
            border.color: Theme.surfaceDeep
        }
        Caption { text: qsTr("Connexion") }
    }
    RowLayout {
        visible: legend.passages >= 0
        spacing: Theme.graphControlGap
        Rectangle { implicitWidth: Theme.graphBadgeSize; implicitHeight: Theme.graphStroke; color: Theme.textSecondary }
        Caption {
            text: legend.passages === 0 ? qsTr("Aucun passage sans connexion")
                : qsTr("Passages sans connexion · %1").arg(legend.passages)
        }
    }
    RowLayout {
        visible: legend.hasSelection
        Rectangle { implicitWidth: Theme.graphBadgeSize; implicitHeight: Theme.graphBadgeSizeSmall; radius: Theme.radiusSm; color: Theme.selectionZone3; border.color: Theme.accent }
        Caption { text: qsTr("Sélection") }
    }
    RowLayout {
        visible: legend.hasLane
        Rectangle { implicitWidth: Theme.graphBadgeSize; implicitHeight: Theme.graphBadgeSizeSmall; radius: Theme.radiusSm; color: Theme.busLane; border.color: Theme.nodeBusLine }
        Caption { text: qsTr("Couloir de bus") }
    }
    Repeater {
        model: legend.states
        delegate: RowLayout {
            id: key
            required property var modelData
            spacing: Theme.graphControlGap
            Shape {
                implicitWidth: Theme.graphBadgeSize
                implicitHeight: Theme.graphBadgeSizeSmall
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: key.modelData.color
                    strokeWidth: key.modelData.stroke
                    strokeStyle: key.modelData.dashed ? ShapePath.DashLine : ShapePath.SolidLine
                    startX: 0
                    startY: Theme.graphBadgeSizeSmall / 2
                    PathLine { x: Theme.graphBadgeSize; y: Theme.graphBadgeSizeSmall / 2 }
                }
            }
            Caption { text: key.modelData.label }
        }
    }
}
