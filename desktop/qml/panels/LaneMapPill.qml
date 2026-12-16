pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Shapes
import SCMixer.Style as Styled
import SCMixer.Theme

// Étape contournée sur la carte (Couloirs § 9.2) : gélule ambre en pointillé, fond bypassFaint opaque,
// nom en mono. Son menu (Couloirs § 10.6) est celui de la carte : LaneMapMenus.openStep.
AbstractButton {
    id: pill
    required property var view
    required property var node
    required property var row
    signal menuRequested(var item, point position)
    signal dragMoved(point delta)
    signal dragEnded(bool commit)
    readonly property var step: node.step
    readonly property bool chosen: view.selectedStep === step.id
    objectName: "lane-pill-" + step.id
    // Une étape masquée montrée le temps de la consultation garde une opacité réduite.
    opacity: node.hidden ? Theme.bypassedOpacity : 1
    Accessible.name: qsTr("%1 · Contournée").arg(view.title(row?.lane, step))
    onClicked: if (row) view.openSheet(row, step)
    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: eventPoint => pill.menuRequested(pill, eventPoint.position)
    }
    Keys.onMenuPressed: pill.menuRequested(pill, Qt.point(pill.width / 2, pill.height / 2))
    DragHandler {
        target: null
        onActiveChanged: if (!active) pill.dragEnded(true)
        onActiveTranslationChanged: if (active) pill.dragMoved(Qt.point(centroid.scenePosition.x - centroid.scenePressPosition.x,
                                                                       centroid.scenePosition.y - centroid.scenePressPosition.y))
    }

    background: Shape {
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: pill.chosen || pill.visualFocus ? Theme.focusRing : Theme.bypass
            strokeWidth: pill.chosen || pill.visualFocus ? Theme.focusRingWidth : 1
            strokeStyle: ShapePath.DashLine
            dashPattern: [3, 3]
            fillColor: Theme.bypassFaint
            PathRectangle { x: 0.5; y: 0.5; width: pill.width - 1; height: pill.height - 1; radius: pill.height / 2 }
        }
    }
    contentItem: Text {
        text: pill.view.title(pill.row?.lane, pill.step)
        color: Theme.bypass
        font.family: Theme.fontMono
        font.pixelSize: Theme.fontMonoTiny
        elide: Text.ElideRight
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        leftPadding: Theme.space2
        rightPadding: Theme.space2
    }
}
