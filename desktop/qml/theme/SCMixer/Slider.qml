import QtQuick
import QtQuick.Controls.Basic as Basic
import SCMixer.Theme

// Curseur horizontal : piste meterTrack remplie en accent, poignée ronde cerclée d'accent,
// halo accentRing au focus clavier. Hauteur totale : subtleHeight.
Basic.Slider {
    id: control
    hoverEnabled: true
    leftPadding: 0
    rightPadding: 0
    topPadding: (Theme.subtleHeight - Theme.sliderHandleSize) / 2
    bottomPadding: topPadding

    background: Rectangle {
        x: control.leftPadding
        y: control.topPadding + (control.availableHeight - height) / 2
        width: control.availableWidth
        height: Theme.sliderTrackHeight
        radius: height / 2
        color: Theme.meterTrack
        Rectangle {
            width: control.visualPosition * parent.width
            height: parent.height
            radius: parent.radius
            color: control.enabled ? Theme.accent : Theme.textDisabled
        }
    }
    handle: Rectangle {
        x: control.leftPadding + control.visualPosition * (control.availableWidth - width)
        y: control.topPadding + (control.availableHeight - height) / 2
        implicitWidth: Theme.sliderHandleSize
        implicitHeight: Theme.sliderHandleSize
        radius: width / 2
        color: Theme.bgInset
        border.width: Theme.focusRingWidth
        border.color: control.enabled ? Theme.accent : Theme.textDisabled
        Rectangle {
            visible: control.visualFocus
            anchors.centerIn: parent
            width: parent.width + 2 * Theme.space1
            height: width
            radius: width / 2
            color: "transparent"
            border.width: Theme.space1
            border.color: Theme.accentRing
        }
    }
}
