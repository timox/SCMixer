import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import SCMixer.Theme

// Bascule à libellé stable (Coupure, Solo, filtres) : affiche l'état confirmé par l'API, émet
// toggled(nouvel état) au clic. Style « subtle » du bouton partagé ; enfoncée = fond onColor plein.
// Pour un état booléen avec son état écrit, voir ToggleSwitch.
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

    implicitWidth: Math.max(implicitHeight, caption.implicitWidth + 2 * Theme.space2)
    implicitHeight: Theme.subtleHeight
    radius: Theme.radiusSmall
    color: checked ? onColor : mouse.containsMouse ? Theme.bgHover : Theme.bgSubtle
    // Sans focus, le contour reste transparent sauf si l'usage le colore (surlignage DSP, erreurs).
    border.color: activeFocus ? (checked ? Theme.textStrong : Theme.focusRing) : "transparent"
    border.width: activeFocus ? Theme.focusRingWidth : 1
    opacity: enabled ? 1 : 0.5

    Text {
        id: caption
        anchors.centerIn: parent
        text: toggle.label
        color: toggle.checked ? Theme.onAccent : Theme.textPrimary
        font.pixelSize: Theme.fontSmall
        font.weight: Font.Medium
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
