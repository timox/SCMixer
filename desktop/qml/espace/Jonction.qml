import QtQuick
import QtQuick.Controls.Basic
import SCMixer.Theme

Item {
    id: grip
    required property Item panel
    required property Item surface
    readonly property var inner: panel.SplitView.view
    readonly property var outer: inner?.SplitView.view
    readonly property bool columns: outer?.orientation === Qt.Horizontal
    readonly property var cells: inner ? Array.from(inner.contentChildren).filter(p => p.visible) : []
    readonly property var groups: outer ? Array.from(outer.contentChildren).filter(p => p.visible) : []
    readonly property int index: cells.indexOf(panel)
    readonly property int groupIndex: groups.indexOf(inner)

    visible: panel.visible && groups.length === 2 && index >= 0 && index < cells.length - 1
    width: 18
    height: 18
    // Les deux zones adjacentes se rencontrent au milieu du séparateur de 8 px.
    x: center.x - width / 2
    y: center.y - height / 2
    readonly property point center: {
        if (!visible) return Qt.point(0, 0)
        const offset = outer.mapToItem(surface, outer.contentItem.x, outer.contentItem.y)
        // Les coordonnées de la cellule changent aussi quand sa voisine est redimensionnée.
        const cellX = panel.x + inner.contentItem.x
        const cellY = panel.y + inner.contentItem.y
        return Qt.point(offset.x + inner.x + (columns ? (groupIndex === 0 ? inner.width + 4 : -4) : cellX + panel.width + 4),
                        offset.y + inner.y + (columns ? cellY + panel.height + 4 : (groupIndex === 0 ? inner.height + 4 : -4)))
    }
    Rectangle {
        anchors.centerIn: parent
        width: 10
        height: 10
        radius: Theme.radiusChip
        color: drag.containsMouse || drag.pressed ? Theme.accent : Theme.textSecondary
        border.color: Theme.bgPanel
    }

    MouseArea {
        id: drag
        anchors.fill: parent
        hoverEnabled: true
        preventStealing: true
        cursorShape: grip.groupIndex === 0 ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor
        property point start
        property var axes: []

        function axis(horizontal, first, second) {
            return { horizontal, first, second,
                     a: horizontal ? first.width : first.height,
                     b: horizontal ? second.width : second.height }
        }
        function resize(pair, delta) {
            const left = pair.first.SplitView
            const right = pair.second.SplitView
            const horizontal = pair.horizontal
            const minA = horizontal ? left.minimumWidth : left.minimumHeight
            const minB = horizontal ? right.minimumWidth : right.minimumHeight
            const maxA = horizontal ? left.maximumWidth : left.maximumHeight
            const maxB = horizontal ? right.maximumWidth : right.maximumHeight
            const lower = Math.max(minA - pair.a, pair.b - maxB)
            const upper = Math.min(maxA - pair.a, pair.b - minB)
            const change = Math.min(upper, Math.max(lower, delta))
            if (horizontal) {
                left.preferredWidth = pair.a + change
                right.preferredWidth = pair.b - change
            } else {
                left.preferredHeight = pair.a + change
                right.preferredHeight = pair.b - change
            }
        }
        onPressed: mouse => {
            start = mapToGlobal(mouse.x, mouse.y)
            axes = [axis(grip.columns, grip.groups[0], grip.groups[1]),
                    axis(!grip.columns, grip.panel, grip.cells[grip.index + 1])]
        }
        onPositionChanged: mouse => {
            if (!pressed || axes.length !== 2) return
            const p = mapToGlobal(mouse.x, mouse.y)
            for (const pair of axes)
                resize(pair, pair.horizontal ? p.x - start.x : p.y - start.y)
        }
        onReleased: axes = []
        onCanceled: axes = []
    }
}
