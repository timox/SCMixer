import QtQuick
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme

Item {
    id: row
    property string stamp: ""
    property string fullStamp: ""
    property string source: ""
    property alias text: message.text
    property color color: Theme.textPrimary
    property bool errorLine: false
    property bool marked: false
    implicitHeight: columns.implicitHeight + 2 * Theme.graphFrameStroke

    Rectangle {
        anchors.fill: parent
        visible: row.marked || row.errorLine
        color: row.errorLine ? Theme.dangerBg : Theme.selectionZone3
        border.color: row.marked ? Theme.accent : color
    }
    RowLayout {
        id: columns
        anchors.fill: parent
        spacing: Theme.graphSectionGap
        Text {
            Layout.preferredWidth: Theme.diagnosticLogTimeWidth
            Layout.alignment: Qt.AlignTop
            text: row.stamp
            font: message.font
            color: Theme.textSecondary
        }
        Rectangle {
            Layout.alignment: Qt.AlignTop
            visible: row.source.length > 0
            implicitWidth: Theme.diagnosticLogSourceWidth
            implicitHeight: sourceName.implicitHeight + 2 * Theme.graphFrameStroke
            radius: height / 2
            color: "transparent"
            border.color: row.errorLine || row.source === "service" ? row.color : Theme.borderStrong
            Text {
                id: sourceName
                anchors.centerIn: parent
                text: row.source
                textFormat: Text.PlainText
                color: row.color
                font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoSmall
            }
        }
        Text {
            id: message
            objectName: "mono-message"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            clip: true
            font.family: Theme.fontMono
            font.pixelSize: Theme.fontMonoNormal
            color: row.color
        }
    }
    HoverHandler { id: hover }
    Styled.ToolTip.visible: hover.hovered && row.fullStamp !== ""
    Styled.ToolTip.text: fullStamp
}
