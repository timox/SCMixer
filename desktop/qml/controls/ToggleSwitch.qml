import SCMixer.Style as Styled
import QtQuick
import SCMixer.Theme

// Interrupteur (direction cible, lot 3) : piste 40 × 22, accent quand actif, état écrit à côté.
// Comme Toggle, il affiche l'état confirmé par l'API et émet toggled(nouvel état) sans changer seul.
Item {
    id: control
    property bool checked: false
    property string label: ""
    property string hint: ""
    property string stateText: checked ? qsTr("Active") : qsTr("Désactivée")
    property bool emphasized: false
    signal toggled(bool value)
    activeFocusOnTab: true
    Accessible.role: Accessible.CheckBox
    Accessible.name: label || stateText
    Accessible.description: hint
    Accessible.checkable: true
    Accessible.checked: checked
    Accessible.onPressAction: if (enabled) toggled(!checked)
    Keys.onSpacePressed: event => { if (!event.isAutoRepeat) toggled(!checked) }
    Keys.onReturnPressed: event => { if (!event.isAutoRepeat) toggled(!checked) }

    implicitWidth: row.implicitWidth
    implicitHeight: Theme.subtleHeight
    opacity: enabled ? 1 : 0.5

    Row {
        id: row
        height: parent.height
        spacing: Theme.space2
        Text {
            visible: text !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: control.label
            color: Theme.textPrimary
            font.pixelSize: Theme.fontSmall
            font.weight: Font.Medium
        }
        Text {
            visible: text !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: control.stateText
            color: Theme.textSecondary
            font.pixelSize: Theme.fontSmall
        }
        Rectangle {
            objectName: "switch-track"
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.switchWidth
            height: Theme.subtleHeight
            radius: height / 2
            color: control.checked ? Theme.accent : Theme.bgSubtle
            border.width: control.activeFocus || control.emphasized ? Theme.focusRingWidth : 1
            border.color: control.activeFocus || control.emphasized ? (control.checked ? Theme.textStrong : Theme.focusRing)
                        : control.checked ? Theme.accent : Theme.controlBorder
            Rectangle {
                width: height
                height: parent.height - 2 * Theme.space1
                radius: height / 2
                anchors.verticalCenter: parent.verticalCenter
                x: control.checked ? parent.width - width - Theme.space1 : Theme.space1
                color: control.checked ? Theme.onAccent : Theme.textSecondary
            }
        }
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        enabled: control.enabled
        hoverEnabled: true
        onClicked: control.toggled(!control.checked)
    }
    Styled.ToolTip.visible: control.hint !== "" && (mouse.containsMouse || activeFocus)
    Styled.ToolTip.text: control.hint
    Styled.ToolTip.delay: 500
}
