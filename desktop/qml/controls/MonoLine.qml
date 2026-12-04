import QtQuick
import QtQuick.Layouts
import SCMixer.Theme

RowLayout {
    id: row
    property string stamp: ""
    property string source: ""
    property alias text: message.text
    property color color: Theme.text
    spacing: Theme.graphSectionGap

    Text {
        Layout.preferredWidth: Theme.fontSmall * 8
        Layout.alignment: Qt.AlignTop
        text: row.stamp
        font: message.font
        color: Theme.textSecondary
    }
    Rectangle {
        Layout.alignment: Qt.AlignTop
        visible: row.source.length > 0
        implicitWidth: sourceName.implicitWidth + Theme.graphSectionGap
        implicitHeight: sourceName.implicitHeight
        radius: height / 2
        color: Theme.surfaceRaised
        Text {
            id: sourceName
            anchors.centerIn: parent
            text: row.source
            textFormat: Text.PlainText
            color: row.color
            font.pixelSize: Theme.fontCaption
        }
    }
    Text {
        id: message
        objectName: "mono-message"
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        clip: true
        font.family: Theme.fontMono
        font.pixelSize: Theme.fontSmall
        color: row.color
    }
}
