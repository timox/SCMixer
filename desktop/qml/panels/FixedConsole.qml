pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic
import SCMixer.Theme
import "../controls"
import "FixedConsole.js" as Plan

Flickable {
    id: consoleView
    objectName: "fixed-console"
    required property var controller
    readonly property var strips: controller.fixedProblem ? [] : Plan.order(controller.lanes)
    contentWidth: Math.max(width, strips.length * 183)
    contentHeight: Math.max(height, 702)
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    ScrollBar.horizontal: ScrollBar {}
    ScrollBar.vertical: ScrollBar {}
    RowLayout {
        width: consoleView.contentWidth
        height: consoleView.contentHeight
        spacing: Theme.space1
        Repeater {
            model: consoleView.strips.length
            FixedStrip {
                required property int index
                controller: consoleView.controller
                lane: consoleView.strips[index] ?? null
                Layout.fillWidth: true
                Layout.preferredWidth: 180
                Layout.fillHeight: true
                Layout.leftMargin: index === consoleView.strips.length-2 ? Theme.space2 : 0
            }
        }
    }
}
