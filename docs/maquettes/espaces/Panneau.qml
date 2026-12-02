import QtQuick
import QtQuick.Controls.Basic
import "../../../desktop/qml/espace" as Espace
import "../../../desktop/qml/controls/Theme.js" as Theme

Espace.Panneau {
    id: panel
    required property string attente
    Label {
        anchors.fill: parent
        padding: 10
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        wrapMode: Text.WordWrap
        text: panel.attente
        color: Theme.dim
    }
}
