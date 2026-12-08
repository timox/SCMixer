import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import SCMixer.Theme

// Bouton à deux états : affiche l'état confirmé par l'API, émet toggled(nouvel état) au clic.
Rectangle {
    id: toggle
    property bool checked: false
    property string label: ""
    property string hint: ""
    property color onColor: Theme.accent
    signal toggled(bool value)
    activeFocusOnTab: true
    Accessible.role: Accessible.CheckBox
    Accessible.name: label
    Accessible.description: hint
    Accessible.checkable: true
    Accessible.checked: checked
    Accessible.onPressAction: if (enabled) toggled(!checked)
    Keys.onSpacePressed: event => { if (!event.isAutoRepeat) toggled(!checked) }
    Keys.onReturnPressed: event => { if (!event.isAutoRepeat) toggled(!checked) }

    implicitWidth: Math.max(44, caption.implicitWidth + 14)
    implicitHeight: 22
    radius: Theme.radiusControl
    color: checked ? onColor : Theme.bgRaised
    border.color: activeFocus ? Theme.accent : Theme.controlBorder
    border.width: activeFocus ? 2 : 1
    opacity: enabled ? 1 : 0.5

    Text {
        id: caption
        anchors.centerIn: parent
        text: toggle.label
        color: toggle.checked ? Theme.onAccent : Theme.textPrimary
        font.pixelSize: Theme.fontSmall
        font.weight: Font.DemiBold
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        enabled: toggle.enabled
        hoverEnabled: true
        onClicked: toggle.toggled(!toggle.checked)
    }
    Styled.ToolTip.visible: toggle.hint !== "" && (mouse.containsMouse || activeFocus)
    Styled.ToolTip.text: toggle.hint
    Styled.ToolTip.delay: 500
}
