import QtQuick
import QtQuick.Controls
import "Theme.js" as Theme

Button {
    property string title: ""
    property bool expanded: false
    property color titleColor: Theme.text

    palette.button: Theme.panel2
    palette.buttonText: titleColor
    text: expanded ? qsTr("▾ %1").arg(title) : qsTr("▸ %1").arg(title)
    Accessible.name: title
    Accessible.description: expanded ? qsTr("Panneau ouvert") : qsTr("Panneau replié")
}
