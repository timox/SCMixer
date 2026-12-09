import QtQuick
import QtQuick.Controls.Basic as Basic
import SCMixer.Theme

// Bouton partagé (direction cible, lot 3). Variantes : primary (accent plein, une seule par écran),
// ghost (contour controlBorder, par défaut), subtle (fond discret, sans contour), danger (texte mute, fond teinté),
// segment (dans un contrôle segmenté). Hauteurs : standard 32, compact 26, small 22.
// checked ou highlighted marque la sélection : fond accentFaint, texte et contour accent.
Basic.Button {
    id: control
    property string variant: "ghost"
    property string size: variant === "subtle" || variant === "segment" ? "small" : "compact"
    readonly property bool selected: checked || highlighted

    hoverEnabled: true
    implicitHeight: size === "standard" ? Theme.controlHeight : size === "small" ? Theme.subtleHeight : Theme.compactHeight
    implicitWidth: Math.max(implicitHeight, implicitContentWidth + leftPadding + rightPadding)
    padding: 0
    leftPadding: Theme.space2
    rightPadding: Theme.space2
    opacity: enabled ? 1 : 0.5
    font.family: Theme.fontSans
    font.pixelSize: Theme.fontSmall
    font.weight: Font.Medium
    Accessible.name: text

    contentItem: Text {
        text: control.text
        font: control.font
        elide: Text.ElideRight
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        color: control.variant === "primary" ? Theme.onAccent
             : control.selected ? Theme.accent
             : control.variant === "danger" ? Theme.mute
             : control.variant === "segment" && !control.hovered ? Theme.textSecondary
             : Theme.textPrimary
    }
    background: Rectangle {
        radius: control.size === "small" ? Theme.radiusSmall : Theme.radiusControl
        color: control.variant === "primary" ? Theme.accent
             : control.selected ? Theme.accentFaint
             : control.variant === "danger" ? Theme.muteFaint
             : control.down || control.hovered ? Theme.bgHover
             : control.variant === "subtle" ? Theme.bgSubtle
             : control.variant === "segment" ? "transparent"
             : Theme.bgSurface
        border.width: control.visualFocus ? Theme.focusRingWidth
                    : control.variant === "ghost" || (control.selected && control.variant !== "segment") ? 1 : 0
        border.color: control.visualFocus ? (control.variant === "primary" ? Theme.textStrong : Theme.focusRing)
                    : control.selected ? Theme.accent
                    : Theme.controlBorder
    }
}
