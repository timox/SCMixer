import QtQuick
import QtQuick.Controls.Basic
import SCMixer.Style as Styled
import SCMixer.Theme

AbstractButton {
    id: control
    required property string kind
    property int badgeSize: Theme.graphBadgeSizeSmall
    property bool iconOnly: false
    property bool centerContents: false
    property bool prominent: false
    property string detail: ""
    property color ink: Theme.textSecondary
    property string tooltip: text
    hoverEnabled: true
    padding: 0
    Accessible.name: tooltip
    Styled.ToolTip.visible: hovered || visualFocus
    Styled.ToolTip.text: tooltip
    contentItem: Item {
        Item {
            anchors.verticalCenter: parent.verticalCenter
            width: control.centerContents ? Math.min(parent.width,control.badgeSize+Theme.radiusSm+caption.implicitWidth) : parent.width
            x: control.centerContents ? (parent.width-width)/2 : 0
            GraphBadge {
                id: badge
                kind: control.kind; size: control.badgeSize
                anchors.verticalCenter: parent.verticalCenter
            }
            Column {
                id: labels
                anchors.left: badge.right; anchors.leftMargin: Theme.radiusSm
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                visible: !control.iconOnly
                Text {
                    id: caption
                    width: parent.width; text: control.text; color: control.ink
                    font.weight:control.prominent ? Font.DemiBold : Font.Normal
                    font.family:Theme.fontFamily; font.pixelSize:Theme.fontCaption; elide: Text.ElideRight
                }
                Repeater {
                    model: control.detail ? control.detail.split("\n") : []
                    delegate: Text {
                        required property string modelData
                        width: labels.width; text: modelData; color: Theme.textSecondary
                        font.family:Theme.fontMono; font.pixelSize:Theme.fontCaption; elide: Text.ElideRight
                    }
                }
            }
        }
    }
    background: null
}


