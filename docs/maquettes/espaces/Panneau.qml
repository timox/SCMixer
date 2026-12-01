import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../../../desktop/qml/controls/Theme.js" as Theme

Rectangle {
    id: panel
    required property string titre
    required property string attente
    property bool ouvert: true
    implicitHeight: ouvert ? 130 : 42
    Layout.fillWidth: true
    Layout.fillHeight: ouvert
    Layout.minimumHeight: ouvert ? 84 : 42
    radius: 5
    color: Theme.panel
    border.color: Theme.line
    clip: true
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 1
        spacing: 0
        Button {
            id: toggle
            Layout.fillWidth: true
            Layout.preferredHeight: 40
            text: panel.titre
            Accessible.name: panel.titre
            checkable: true
            checked: panel.ouvert
            onClicked: panel.ouvert = checked
            background: Rectangle {
                color: toggle.hovered ? Theme.line : Theme.panel2
                border.width: toggle.visualFocus ? 2 : 0
                border.color: Theme.accent
            }
            contentItem: Label {
                leftPadding: 8
                verticalAlignment: Text.AlignVCenter
                text: (panel.ouvert ? "▾   " : "▸   ") + toggle.text
                font.bold: true
                color: Theme.text
            }
        }
        Label {
            visible: panel.ouvert
            Layout.fillWidth: true
            Layout.fillHeight: true
            padding: 12
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            wrapMode: Text.WordWrap
            text: panel.attente
            color: Theme.dim
        }
    }
}
