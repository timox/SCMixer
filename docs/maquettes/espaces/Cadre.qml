import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../../../desktop/qml/controls/Theme.js" as Theme

import "../../../desktop/qml/espace" as Espace

Espace.FenetrePanneaux {
    id: window
    required property string espace
    title: "SCMixer — " + espace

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
