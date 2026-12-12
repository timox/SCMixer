import QtQuick
import QtQuick.Controls.Basic
import SCMixer.Style as Styled
import SCMixer.Theme

// Menu contextuel de la carte des couloirs (Couloirs § 10.6) : fond surélevé, filet, rayon du thème.
Styled.Menu {
    id: menu
    padding: Theme.space1
    // Le menu reste dans la fenêtre.
    margins: Theme.space2
    topPadding: Theme.space1
    bottomPadding: Theme.space1
    // Largeur : la plus longue entrée, au moins laneMapMenuWidth.
    onAboutToShow: {
        let widest = Theme.laneMapMenuWidth
        for (let i = 0; i < count; i++)
            widest = Math.max(widest, itemAt(i)?.implicitWidth ?? 0)
        width = widest + leftPadding + rightPadding
    }
    delegate: LaneMapMenuItem {}
    background: Rectangle {
        implicitWidth: Theme.laneMapMenuWidth
        radius: Theme.radiusSmall
        color: Theme.bgRaised
        border.color: Theme.borderStrong
    }
}
