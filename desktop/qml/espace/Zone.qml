import QtQuick
import QtQuick.Controls.Basic
import "../controls/Theme.js" as Theme

SplitView {
    id: split
    readonly property int epaisseur: 8
    readonly property var elementsVisibles: Array.from(contentChildren).filter(item => item.visible)
    function minimum(horizontal) {
        const inline = (orientation === Qt.Horizontal) === horizontal
        const sizes = elementsVisibles.map(item => horizontal ? item.SplitView.minimumWidth : item.SplitView.minimumHeight)
        return inline ? sizes.reduce((a, b) => a + b, 0) + Math.max(0, sizes.length - 1) * epaisseur
                      : Math.max(0, ...sizes)
    }
    SplitView.minimumWidth: minimum(true)
    SplitView.minimumHeight: minimum(false)
    handle: Rectangle {
        implicitWidth: split.epaisseur
        implicitHeight: split.epaisseur
        color: SplitHandle.pressed || SplitHandle.hovered ? Theme.accent : Theme.bg
        Rectangle {
            anchors.centerIn: parent
            width: split.orientation === Qt.Horizontal ? 2 : 32
            height: split.orientation === Qt.Horizontal ? 32 : 2
            color: Theme.dim
        }
    }
}
