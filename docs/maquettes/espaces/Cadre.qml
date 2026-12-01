import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../../../desktop/qml/controls/Theme.js" as Theme

ApplicationWindow {
    id: window
    required property string espace
    width: 1120
    height: 680
    minimumWidth: 760
    minimumHeight: 520
    visible: true
    color: Theme.bg
    title: "SCMixer — " + espace
    font.family: "Segoe UI"
    palette.windowText: Theme.text
    palette.text: Theme.text
    palette.buttonText: Theme.text
    palette.button: Theme.panel2
    palette.window: Theme.panel
    palette.highlight: Theme.accent

    header: ToolBar {
        implicitHeight: 52
        background: Rectangle { color: Theme.panel }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 16
            anchors.rightMargin: 16
            spacing: 16
            Label { text: "SCMixer"; font.bold: true; color: Theme.text; font.pixelSize: 20 }
            Label { text: window.espace; color: Theme.accent }
            Item { Layout.fillWidth: true }
            Label { text: "Moteur hors ligne"; color: Theme.dim }
            Button { text: "Panic"; enabled: false }
        }
    }
}
